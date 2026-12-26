use std::{
    collections::BTreeMap,
    net::SocketAddr,
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

use bytes::Bytes;
use quinn::{ClientConfig, Connection, Endpoint, TransportConfig};
use uuid::Uuid;

/// 48 kHz, mono, 20 ms Opus frame.
pub const SAMPLE_RATE: u32 = 48_000;
pub const CHANNELS: usize = 1;
pub const FRAME_SAMPLES: usize = 960; // 20 ms @ 48 kHz
/// ALPN protocol id for the voice transport.
pub const VOICE_ALPN: &[u8] = b"watchto-voice/1";
const FRAME_MAGIC: &[u8; 4] = b"WVT1";
const JOIN_MAGIC: &[u8; 4] = b"WVJ1";
/// Maximum encoded Opus payload accepted in one datagram.
pub const MAX_PAYLOAD: usize = 1200;
/// Fixed frame header: magic(4)+room(16)+sender(16)+seq(4)+ts(8)+len(2).
pub const FRAME_HEADER: usize = 50;

#[derive(Debug, thiserror::Error)]
pub enum VoiceError {
    #[error("frame too short")]
    FrameTooShort,
    #[error("bad frame magic")]
    BadMagic,
    #[error("bad join magic")]
    BadJoin,
    #[error("payload too large: {0}")]
    PayloadTooLarge(usize),
    #[error("length mismatch")]
    LengthMismatch,
    #[error("opus codec error: {0}")]
    Codec(String),
    #[error("transport error: {0}")]
    Transport(String),
    #[error("unauthorized voice session")]
    Unauthorized,
    #[error("io error: {0}")]
    Io(String),
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

/// A single encoded audio frame travelling over QUIC datagrams.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AudioFrame {
    pub room_id: Uuid,
    pub sender_id: Uuid,
    pub sequence: u32,
    pub timestamp_ms: u64,
    pub payload: Vec<u8>,
}

impl AudioFrame {
    pub fn encode(&self) -> Result<Vec<u8>, VoiceError> {
        if self.payload.len() > MAX_PAYLOAD {
            return Err(VoiceError::PayloadTooLarge(self.payload.len()));
        }
        let mut out = Vec::with_capacity(FRAME_HEADER + self.payload.len());
        out.extend_from_slice(FRAME_MAGIC);
        out.extend_from_slice(self.room_id.as_bytes());
        out.extend_from_slice(self.sender_id.as_bytes());
        out.extend_from_slice(&self.sequence.to_be_bytes());
        out.extend_from_slice(&self.timestamp_ms.to_be_bytes());
        out.extend_from_slice(&(self.payload.len() as u16).to_be_bytes());
        out.extend_from_slice(&self.payload);
        Ok(out)
    }

    pub fn decode(bytes: &[u8]) -> Result<AudioFrame, VoiceError> {
        if bytes.len() < FRAME_HEADER {
            return Err(VoiceError::FrameTooShort);
        }
        if &bytes[0..4] != FRAME_MAGIC {
            return Err(VoiceError::BadMagic);
        }
        let room_id = Uuid::from_slice(&bytes[4..20]).map_err(|_| VoiceError::FrameTooShort)?;
        let sender_id = Uuid::from_slice(&bytes[20..36]).map_err(|_| VoiceError::FrameTooShort)?;
        let sequence = u32::from_be_bytes(bytes[36..40].try_into().unwrap());
        let timestamp_ms = u64::from_be_bytes(bytes[40..48].try_into().unwrap());
        let len = u16::from_be_bytes(bytes[48..50].try_into().unwrap()) as usize;
        if len > MAX_PAYLOAD {
            return Err(VoiceError::PayloadTooLarge(len));
        }
        if bytes.len() != FRAME_HEADER + len {
            return Err(VoiceError::LengthMismatch);
        }
        Ok(AudioFrame {
            room_id,
            sender_id,
            sequence,
            timestamp_ms,
            payload: bytes[FRAME_HEADER..].to_vec(),
        })
    }
}

/// The first datagram a client sends: a room join authenticated by a bearer token.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct JoinRequest {
    pub room_id: Uuid,
    pub identity_id: Uuid,
    pub token: String,
}

impl JoinRequest {
    pub fn encode(&self) -> Result<Vec<u8>, VoiceError> {
        let token = self.token.as_bytes();
        if token.len() > u8::MAX as usize {
            return Err(VoiceError::PayloadTooLarge(token.len()));
        }
        let mut out = Vec::with_capacity(4 + 16 + 16 + 1 + token.len());
        out.extend_from_slice(JOIN_MAGIC);
        out.extend_from_slice(self.room_id.as_bytes());
        out.extend_from_slice(self.identity_id.as_bytes());
        out.push(token.len() as u8);
        out.extend_from_slice(token);
        Ok(out)
    }

    pub fn decode(bytes: &[u8]) -> Result<JoinRequest, VoiceError> {
        if bytes.len() < 4 + 16 + 16 + 1 {
            return Err(VoiceError::FrameTooShort);
        }
        if &bytes[0..4] != JOIN_MAGIC {
            return Err(VoiceError::BadJoin);
        }
        let room_id = Uuid::from_slice(&bytes[4..20]).map_err(|_| VoiceError::FrameTooShort)?;
        let identity_id =
            Uuid::from_slice(&bytes[20..36]).map_err(|_| VoiceError::FrameTooShort)?;
        let len = bytes[36] as usize;
        if bytes.len() != 37 + len {
            return Err(VoiceError::LengthMismatch);
        }
        let token = String::from_utf8(bytes[37..].to_vec()).map_err(|_| VoiceError::BadJoin)?;
        Ok(JoinRequest {
            room_id,
            identity_id,
            token,
        })
    }
}

/// Opus encoder/decoder pair for 48 kHz mono 20 ms frames.
pub struct OpusCodec {
    encoder: opus::Encoder,
    decoder: opus::Decoder,
}

impl OpusCodec {
    pub fn set_bitrate(&mut self, bits: i32) -> Result<(), VoiceError> {
        self.encoder
            .set_bitrate(opus::Bitrate::Bits(bits))
            .map_err(|error| VoiceError::Codec(error.to_string()))
    }
    pub fn new() -> Result<Self, VoiceError> {
        let encoder =
            opus::Encoder::new(SAMPLE_RATE, opus::Channels::Mono, opus::Application::Voip)
                .map_err(|e| VoiceError::Codec(e.to_string()))?;
        let decoder = opus::Decoder::new(SAMPLE_RATE, opus::Channels::Mono)
            .map_err(|e| VoiceError::Codec(e.to_string()))?;
        Ok(Self { encoder, decoder })
    }

    /// Encodes exactly [`FRAME_SAMPLES`] interleaved i16 samples.
    pub fn encode(&mut self, pcm: &[i16]) -> Result<Vec<u8>, VoiceError> {
        if pcm.len() != FRAME_SAMPLES {
            return Err(VoiceError::Codec(format!(
                "expected {FRAME_SAMPLES} samples, got {}",
                pcm.len()
            )));
        }
        let mut out = vec![0u8; MAX_PAYLOAD];
        let n = self
            .encoder
            .encode(pcm, &mut out)
            .map_err(|e| VoiceError::Codec(e.to_string()))?;
        out.truncate(n);
        Ok(out)
    }

    /// Decodes one Opus payload into up to [`FRAME_SAMPLES`] PCM samples.
    pub fn decode(&mut self, payload: &[u8]) -> Result<Vec<i16>, VoiceError> {
        if payload.is_empty() {
            return Err(VoiceError::Codec("empty payload".into()));
        }
        let mut pcm = vec![0i16; FRAME_SAMPLES];
        let n = self
            .decoder
            .decode(payload, &mut pcm, false)
            .map_err(|e| VoiceError::Codec(e.to_string()))?;
        pcm.truncate(n);
        Ok(pcm)
    }
}

/// Root-mean-square level of PCM in `0.0..=1.0`.
pub fn frame_level(pcm: &[i16]) -> f32 {
    if pcm.is_empty() {
        return 0.0;
    }
    let sum: f64 = pcm
        .iter()
        .map(|&s| {
            let v = s as f64 / i16::MAX as f64;
            v * v
        })
        .sum();
    ((sum / pcm.len() as f64).sqrt() as f32).clamp(0.0, 1.0)
}

/// Simple VAD decision from level and a threshold.
pub fn is_speaking(level: f32, threshold: f32) -> bool {
    level >= threshold
}

#[derive(Debug, PartialEq, Eq)]
pub enum PushOutcome {
    Buffered,
    Duplicate,
    Late,
}

/// Bounded reorder buffer keyed by sequence number.
pub struct JitterBuffer {
    capacity: usize,
    next_seq: Option<u32>,
    buffer: BTreeMap<u32, Vec<u8>>,
}

impl JitterBuffer {
    pub fn new(capacity: usize) -> Self {
        Self {
            capacity: capacity.max(1),
            next_seq: None,
            buffer: BTreeMap::new(),
        }
    }

    pub fn push(&mut self, seq: u32, payload: Vec<u8>) -> PushOutcome {
        if let Some(next) = self.next_seq {
            if seq < next {
                return PushOutcome::Late;
            }
        }
        if self.buffer.contains_key(&seq) {
            return PushOutcome::Duplicate;
        }
        if self.buffer.len() >= self.capacity {
            // Drop the oldest buffered frame to stay bounded.
            if let Some((&oldest, _)) = self.buffer.iter().next() {
                self.buffer.remove(&oldest);
            }
        }
        self.buffer.insert(seq, payload);
        PushOutcome::Buffered
    }

    /// Returns the next in-order frame, skipping a permanent gap when the head is absent.
    pub fn pop_next(&mut self) -> Option<(u32, Vec<u8>)> {
        match self.next_seq {
            Some(next) => {
                if let Some(payload) = self.buffer.remove(&next) {
                    self.next_seq = Some(next.wrapping_add(1));
                    Some((next, payload))
                } else if let Some((&lowest, _)) = self.buffer.iter().next() {
                    // Advance past a gap that will never fill.
                    self.next_seq = Some(lowest);
                    let payload = self.buffer.remove(&lowest).unwrap();
                    self.next_seq = Some(lowest.wrapping_add(1));
                    Some((lowest, payload))
                } else {
                    None
                }
            }
            None => {
                let (&lowest, _) = self.buffer.iter().next()?;
                let payload = self.buffer.remove(&lowest).unwrap();
                self.next_seq = Some(lowest.wrapping_add(1));
                Some((lowest, payload))
            }
        }
    }

    pub fn len(&self) -> usize {
        self.buffer.len()
    }

    pub fn is_empty(&self) -> bool {
        self.buffer.is_empty()
    }
}

#[allow(deprecated)]
fn provider() -> Arc<rustls::crypto::CryptoProvider> {
    Arc::new(rustls::crypto::ring::default_provider())
}

#[cfg(target_os = "android")]
#[derive(Debug)]
struct AndroidUdpSocket {
    socket: tokio::net::UdpSocket,
}

#[cfg(target_os = "android")]
impl quinn::AsyncUdpSocket for AndroidUdpSocket {
    fn create_io_poller(self: Arc<Self>) -> std::pin::Pin<Box<dyn quinn::UdpPoller>> {
        Box::pin(AndroidUdpPoller { socket: self })
    }

    fn try_send(&self, transmit: &quinn::udp::Transmit<'_>) -> std::io::Result<()> {
        if transmit.segment_size.is_some() {
            return Err(std::io::Error::new(
                std::io::ErrorKind::Unsupported,
                "udp segmentation unsupported by Android fallback",
            ));
        }
        self.socket
            .try_send_to(transmit.contents, transmit.destination)
            .map(|_| ())
    }

    fn poll_recv(
        &self,
        cx: &mut std::task::Context<'_>,
        bufs: &mut [std::io::IoSliceMut<'_>],
        meta: &mut [quinn::udp::RecvMeta],
    ) -> std::task::Poll<std::io::Result<usize>> {
        if bufs.is_empty() || meta.is_empty() {
            return std::task::Poll::Ready(Ok(0));
        }
        let mut read_buf = tokio::io::ReadBuf::new(&mut bufs[0]);
        match self.socket.poll_recv_from(cx, &mut read_buf) {
            std::task::Poll::Ready(Ok(addr)) => {
                let len = read_buf.filled().len();
                meta[0] = quinn::udp::RecvMeta {
                    addr,
                    len,
                    stride: len,
                    ecn: None,
                    dst_ip: None,
                };
                std::task::Poll::Ready(Ok(1))
            }
            std::task::Poll::Ready(Err(error)) => std::task::Poll::Ready(Err(error)),
            std::task::Poll::Pending => std::task::Poll::Pending,
        }
    }

    fn local_addr(&self) -> std::io::Result<SocketAddr> {
        self.socket.local_addr()
    }
}

#[cfg(target_os = "android")]
#[derive(Debug)]
struct AndroidUdpPoller {
    socket: Arc<AndroidUdpSocket>,
}

#[cfg(target_os = "android")]
impl quinn::UdpPoller for AndroidUdpPoller {
    fn poll_writable(
        self: std::pin::Pin<&mut Self>,
        cx: &mut std::task::Context<'_>,
    ) -> std::task::Poll<std::io::Result<()>> {
        self.socket.socket.poll_send_ready(cx)
    }
}

fn client_endpoint(bind_addr: SocketAddr) -> Result<Endpoint, VoiceError> {
    #[cfg(target_os = "android")]
    {
        let socket = std::net::UdpSocket::bind(bind_addr)
            .map_err(|error| VoiceError::Io(error.to_string()))?;
        socket
            .set_nonblocking(true)
            .map_err(|error| VoiceError::Io(error.to_string()))?;
        let socket = tokio::net::UdpSocket::from_std(socket)
            .map_err(|error| VoiceError::Io(error.to_string()))?;
        let socket = Arc::new(AndroidUdpSocket { socket });
        Endpoint::new_with_abstract_socket(
            quinn::EndpointConfig::default(),
            None,
            socket,
            Arc::new(quinn::TokioRuntime),
        )
        .map_err(|error| VoiceError::Io(error.to_string()))
    }
    #[cfg(not(target_os = "android"))]
    Endpoint::client(bind_addr).map_err(|error| VoiceError::Io(error.to_string()))
}

fn client_config(
    certificate: rustls::pki_types::CertificateDer<'static>,
) -> Result<ClientConfig, VoiceError> {
    let mut roots = rustls::RootCertStore::empty();
    roots
        .add(certificate)
        .map_err(|err| VoiceError::Transport(err.to_string()))?;
    let mut crypto = rustls::ClientConfig::builder_with_provider(provider())
        .with_safe_default_protocol_versions()
        .map_err(|e| VoiceError::Transport(e.to_string()))?
        .with_root_certificates(roots)
        .with_no_client_auth();
    crypto.alpn_protocols = vec![VOICE_ALPN.to_vec()];
    let mut client = ClientConfig::new(Arc::new(
        quinn::crypto::rustls::QuicClientConfig::try_from(crypto)
            .map_err(|e| VoiceError::Transport(e.to_string()))?,
    ));
    let mut transport = TransportConfig::default();
    transport.keep_alive_interval(Some(std::time::Duration::from_secs(5)));
    transport.datagram_send_buffer_size(4096);
    transport.datagram_receive_buffer_size(Some(16384));
    client.transport_config(Arc::new(transport));
    Ok(client)
}

/// A client speaking into (and listening from) a voice relay room.
pub struct VoiceClient {
    endpoint: Endpoint,
    conn: Connection,
    room_id: Uuid,
    identity_id: Uuid,
    sequence: u32,
}

impl VoiceClient {
    pub async fn connect_remote(
        address: SocketAddr,
        certificate: Vec<u8>,
        room: Uuid,
        identity: Uuid,
        token: &str,
    ) -> Result<Self, VoiceError> {
        let mut endpoint = client_endpoint(
            if address.is_ipv4() {
                "0.0.0.0:0"
            } else {
                "[::]:0"
            }
            .parse()
            .unwrap(),
        )?;
        endpoint.set_default_client_config(client_config(certificate.into())?);
        let conn = endpoint
            .connect(address, "localhost")
            .map_err(|e| VoiceError::Transport(e.to_string()))?
            .await
            .map_err(|e| VoiceError::Transport(e.to_string()))?;
        let join = JoinRequest {
            room_id: room,
            identity_id: identity,
            token: token.to_string(),
        };
        let (mut request, mut reply) = conn
            .open_bi()
            .await
            .map_err(|err| VoiceError::Transport(err.to_string()))?;
        request
            .write_all(&join.encode()?)
            .await
            .map_err(|err| VoiceError::Transport(err.to_string()))?;
        request.finish().map_err(|_| VoiceError::Unauthorized)?;
        if reply
            .read_to_end(2)
            .await
            .map_err(|_| VoiceError::Unauthorized)?
            != b"ok"
        {
            return Err(VoiceError::Unauthorized);
        }
        Ok(Self {
            endpoint,
            conn,
            room_id: room,
            identity_id: identity,
            sequence: 0,
        })
    }

    pub fn connection(&self) -> &Connection {
        &self.conn
    }

    /// Sends one Opus payload; returns its sequence number.
    pub fn send_audio(&mut self, opus_payload: &[u8]) -> Result<u32, VoiceError> {
        let seq = self.sequence;
        let frame = AudioFrame {
            room_id: self.room_id,
            sender_id: self.identity_id,
            sequence: seq,
            timestamp_ms: now_ms(),
            payload: opus_payload.to_vec(),
        };
        self.conn
            .send_datagram(Bytes::from(frame.encode()?))
            .map_err(|e| VoiceError::Transport(e.to_string()))?;
        self.sequence = self.sequence.wrapping_add(1);
        Ok(seq)
    }

    /// Receives one relayed audio frame.
    pub async fn recv_audio(&self) -> Result<AudioFrame, VoiceError> {
        let bytes = self
            .conn
            .read_datagram()
            .await
            .map_err(|e| VoiceError::Transport(e.to_string()))?;
        AudioFrame::decode(&bytes)
    }

    pub fn close(self) {
        self.conn.close(0u32.into(), b"bye");
        self.endpoint.close(0u32.into(), b"bye");
    }
}
