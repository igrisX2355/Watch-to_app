use super::*;
use crate::voice_transport::*;
use base64::Engine;
use tokio::time::{Duration, Instant};
use uuid::Uuid;

struct Peer {
    codec: OpusCodec,
    queue: JitterBuffer,
    last: Instant,
    started: bool,
}

enum Transport {
    Quinn(VoiceClient),
    Moq(managed::Voice),
}

impl Transport {
    async fn recv(&mut self) -> anyhow::Result<AudioFrame> {
        match self {
            Self::Quinn(client) => Ok(client.recv_audio().await?),
            Self::Moq(client) => client.recv().await,
        }
    }

    fn send(&mut self, bytes: Vec<u8>) -> anyhow::Result<()> {
        match self {
            Self::Quinn(client) => {
                client.send_audio(&bytes)?;
            }
            Self::Moq(client) => client.send(bytes),
        }
        Ok(())
    }
}

async fn connect(
    media: &Media,
    config: &Value,
    room: Uuid,
    user: Uuid,
) -> anyhow::Result<Transport> {
    if config["transport"] == "moq" {
        return Ok(Transport::Moq(
            managed::Voice::connect(media, config, room, user).await?,
        ));
    }
    let field = |name: &str| {
        config[name]
            .as_str()
            .ok_or_else(|| anyhow::anyhow!("missing field"))
    };
    let certificate = base64::engine::general_purpose::STANDARD.decode(field("certificate")?)?;
    let port = u16::try_from(config["port"].as_u64().unwrap_or_default())?;
    let mut connected = None;
    for address in tokio::net::lookup_host((field("host")?, port)).await? {
        if let Ok(Ok(client)) = tokio::time::timeout(
            Duration::from_secs(4),
            VoiceClient::connect_remote(address, certificate.clone(), room, user, field("token")?),
        )
        .await
        {
            connected = Some(client);
            break;
        }
    }
    Ok(Transport::Quinn(
        connected.ok_or_else(|| anyhow::anyhow!("relay unavailable"))?,
    ))
}

pub(super) async fn run(media: Arc<Media>, mut config: Value) -> anyhow::Result<()> {
    Uuid::parse_str(config["room"].as_str().unwrap_or_default())?;
    Uuid::parse_str(config["user"].as_str().unwrap_or_default())?;
    #[cfg(windows)]
    super::windows::audio(media.clone(), config.clone());
    media.voice_publisher.store(config["publisher"] == true, Ordering::Release);
    let mut failures = 0u32;
    loop {
        if media.voice_denied.load(Ordering::Acquire) { anyhow::bail!("voice access ended"); }
        if config["transport"] == "moq" { config["publisher"] = json!(media.voice_publisher.load(Ordering::Acquire)); }
        if let Some(ticket) = media.voice_ticket.lock().unwrap().clone() { config["ticket"] = ticket.into(); }
        let result = session(media.clone(), config.clone()).await;
        if result.is_err() { media.relay_failures.fetch_add(1, Ordering::Relaxed); }
        if config["transport"] != "moq" { return result; }
        if media.connected.swap(false, Ordering::AcqRel) { failures = 0; }
        media.voice_tokens.lock().unwrap().take();
        media.capture.lock().unwrap().clear();
        media.output.lock().unwrap().clear();
        media.levels.lock().unwrap().clear();
        tokio::time::sleep(Duration::from_millis(250 << failures.min(4))).await;
        failures = failures.saturating_add(1);
    }
}

async fn session(media: Arc<Media>, config: Value) -> anyhow::Result<()> {
    let room = Uuid::parse_str(config["room"].as_str().unwrap_or_default())?;
    let user = Uuid::parse_str(config["user"].as_str().unwrap_or_default())?;
    let mut client = connect(&media, &config, room, user).await?;
    let mut codec = OpusCodec::new()?;
    codec.set_bitrate(48000)?;
    let mut peers = HashMap::<Uuid, Peer>::new();
    let mut tick = tokio::time::interval(Duration::from_millis(20));
    tick.set_missed_tick_behavior(tokio::time::MissedTickBehavior::Skip);
    media.connected.store(true, Ordering::Release);
    let managed = config["transport"] == "moq";
    let publisher = config["publisher"] == true;
    loop {
        tokio::select! {
            packet=client.recv()=>{
                let packet=packet?;
                media.received_frames.fetch_add(1, Ordering::Relaxed);
                if packet.sender_id==user || packet.room_id!=room || !media.speaker.load(Ordering::Acquire){continue;}
                if !peers.contains_key(&packet.sender_id) && peers.len()>=16{continue;}
                let peer=peers.entry(packet.sender_id).or_insert_with(||Peer{codec:OpusCodec::new().unwrap(),queue:JitterBuffer::new(4),last:Instant::now(),started:false});
                peer.last=Instant::now();peer.queue.push(packet.sequence,packet.payload);
            }
            _=tick.tick()=>{
                if media.voice_denied.load(Ordering::Acquire) || (managed && publisher != media.voice_publisher.load(Ordering::Acquire)) {
                    anyhow::bail!("voice authorization changed");
                }
                let mut levels=HashMap::new();
                let rtt=match &client {Transport::Quinn(session)=>session.connection().rtt().as_millis() as u32,Transport::Moq(_)=>0};
                media.rtt.store(rtt,Ordering::Relaxed);
                if media.mic.load(Ordering::Acquire){
                    if let Some(pcm)=media.capture.lock().unwrap().pop_front(){
                        levels.insert(user.to_string(),frame_level(&pcm));
                        client.send(codec.encode(&pcm)?)?;
                        media.sent_frames.fetch_add(1, Ordering::Relaxed);
                    }
                }
                peers.retain(|_,peer|peer.last.elapsed()<Duration::from_millis(500));
                let mut mixed=[0i32;FRAME_SAMPLES];
                for (sender,peer) in &mut peers {
                    if !peer.started && peer.queue.len()<2 && peer.last.elapsed()<Duration::from_millis(35){continue;}
                    peer.started=true;
                    let Some((_,payload))=peer.queue.pop_next() else {continue};
                    let Ok(samples)=peer.codec.decode(&payload) else {continue};
                    levels.insert(sender.to_string(),frame_level(&samples));
                    for (acc,sample) in mixed.iter_mut().zip(samples){*acc+=i32::from(sample);}
                }
                *media.levels.lock().unwrap()=levels;
                if media.speaker.load(Ordering::Acquire){
                    let gain=media.volume.load(Ordering::Relaxed) as i32;
                    let mut output=media.output.lock().unwrap();
                    if output.len()>=3{output.pop_front();}
                    output.push_back(mixed.into_iter().map(|sample|(sample*gain/100).clamp(-32768,32767) as i16).collect());
                }else{peers.clear();}
            }
        }
    }
}
