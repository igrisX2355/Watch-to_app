use super::*;
use crate::voice_transport::{AudioFrame, MAX_PAYLOAD};
use moq_net::{frame::Frame, origin::RouteKind, Timescale, Timestamp};
use tokio::{sync::mpsc, task::JoinSet};
use uuid::Uuid;

pub(super) struct Voice {
    incoming: mpsc::Receiver<AudioFrame>,
    outgoing: watch::Sender<Vec<u8>>,
    worker: JoinHandle<anyhow::Result<()>>,
}

impl Drop for Voice {
    fn drop(&mut self) {
        self.worker.abort();
    }
}

impl Voice {
    pub async fn connect(
        media: &Media,
        config: &Value,
        room: Uuid,
        user: Uuid,
    ) -> anyhow::Result<Self> {
        let (client, url) = screen::client(config)?;
        let local = moq_tokio::origin::spawn();
        let remote = moq_tokio::origin::spawn();
        let consumer = remote.consume();
        let mut routes = consumer.routes();
        let mut client = client.with_subscriber(remote);
        let mut source = None;
        if config["publisher"] == true {
            let path = format!("voice/{user}");
            let route = local.route(path.as_str(), Default::default())?;
            let track = route
                .broadcast()
                .create_track(
                    "opus",
                    moq_net::track::Info::default().with_timescale(Timescale::MILLI).with_priority(100),
                )
                .ok_or_else(|| anyhow::anyhow!("voice track"))?;
            source = Some((route, track));
            client = client.with_publisher(&local);
        }
        let connection = client.connect(url).await?;
        *media.voice_tokens.lock().unwrap() = Some(connection.tokens());
        let (deliver, incoming) = mpsc::channel(32);
        let (outgoing, mut capture) = watch::channel(Vec::new());
        let worker = tokio::spawn(async move {
            let _local = local;
            let mut readers = JoinSet::new();
            let mut active = HashMap::<Uuid, tokio::task::AbortHandle>::new();
            let start = std::time::Instant::now();
            loop {
                tokio::select! {
                    _ = connection.closed()=>break,
                    completed = readers.join_next_with_id(), if !readers.is_empty()=>{
                        if let Some(completed)=completed {
                            let id=match completed {Ok((id,_))=>id,Err(error)=>error.id()};
                            let sender=active.iter().find_map(|(sender,task)|(task.id()==id).then_some(*sender));
                            if let Some(sender)=sender {
                                active.remove(&sender);
                                anyhow::bail!("voice subscription ended after bounded recovery");
                            }
                        }
                    },
                    changed=capture.changed()=>{
                        changed?;
                        let bytes=capture.borrow_and_update().clone();
                        if let Some((_,track))=&mut source {
                            let timestamp=Timestamp::from_millis(start.elapsed().as_millis() as u64)?;
                            track.write_frame(Frame::new(timestamp,bytes::Bytes::from(bytes)))?;
                        }
                    }
                    event=routes.next()=>{
                        let Some(event)=event else {break};
                        let path=event.announce.prefix.to_string();
                        let Some(sender)=path.strip_prefix("voice/").and_then(|value|Uuid::parse_str(value).ok()) else {continue};
                        if sender==user || path!=format!("voice/{sender}") {continue;}
                        if matches!(event.kind,RouteKind::End|RouteKind::Offline|RouteKind::Restart) {
                            if let Some(task)=active.remove(&sender){task.abort();}
                        }
                        if !matches!(event.kind,RouteKind::Start|RouteKind::Restart) || active.len()>=16 || active.contains_key(&sender){continue;}
                        let receiver=consumer.clone();
                        let output=deliver.clone();
                        let handle=readers.spawn(async move {
                            let mut sequence=0u32;
                            let mut failures=0u32;
                            loop {
                                #[allow(unexpected_cfgs)]
                                #[cfg(all(test,watchto_voice_frames))]
                                crate::voice_reader_tests::record_attempt(room,failures);
                                let result: anyhow::Result<()>=async {
                                    let broadcast=receiver.request(path.as_str(),None).await?;
                                    let mut track=broadcast.track("opus")?.subscribe(None).await?;
                                    while let Some(mut group)=track.recv_group().await? {
                                        let Ok(Some(frame))=group.read_frame().await else {continue};
                                        if frame.payload.is_empty() || frame.payload.len()>MAX_PAYLOAD {continue;}
                                        let packet=AudioFrame{room_id:room,sender_id:sender,sequence,timestamp_ms:start.elapsed().as_millis() as u64,payload:frame.payload.to_vec()};
                                        if output.try_send(packet).is_ok(){failures=0;}
                                        sequence=sequence.wrapping_add(1);
                                    }
                                    anyhow::bail!("voice track ended")
                                }.await;
                                failures+=1;
                                if failures>3{return result;}
                                tokio::time::sleep(std::time::Duration::from_millis(250u64 << (failures-1))).await;
                            }
                        });
                        active.insert(sender,handle);
                    }
                }
            }
            Ok(())
        });
        Ok(Self {
            incoming,
            outgoing,
            worker,
        })
    }

    pub async fn recv(&mut self) -> anyhow::Result<AudioFrame> {
        self.incoming
            .recv()
            .await
            .ok_or_else(|| anyhow::anyhow!("MoQ voice closed"))
    }

    pub fn send(&self, bytes: Vec<u8>) {
        self.outgoing.send_replace(bytes);
    }
}
