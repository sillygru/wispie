//! Secrets in the system keychain. There is no plaintext fallback: a failure is an error.

use gpui::App;
use tokio::sync::{mpsc, oneshot};

const USER: &str = "wispie";

enum Request {
    Read(oneshot::Sender<Result<Option<Vec<u8>>, String>>),
    Write(Vec<u8>, oneshot::Sender<Result<(), String>>),
    Delete(oneshot::Sender<Result<(), String>>),
}

/// Reaches the keychain from worker threads; GPUI only offers it on the main one.
#[derive(Clone)]
pub struct Secrets(mpsc::UnboundedSender<(&'static str, Request)>);

impl Secrets {
    pub fn new(cx: &App) -> Self {
        let (sender, mut requests) = mpsc::unbounded_channel::<(&'static str, Request)>();
        cx.spawn(async move |cx| {
            // One at a time, so an older token never lands over a newer one.
            while let Some((name, request)) = requests.recv().await {
                match request {
                    Request::Read(reply) => {
                        let _ = reply.send(match cx.update(|cx| cx.read_credentials(name)) {
                            Ok(task) => task
                                .await
                                .map(|found| found.map(|(_, secret)| secret))
                                .map_err(|error| error.to_string()),
                            Err(error) => Err(error.to_string()),
                        });
                    }
                    Request::Write(secret, reply) => {
                        let _ = reply.send(
                            match cx.update(|cx| cx.write_credentials(name, USER, &secret)) {
                                Ok(task) => task.await.map_err(|error| error.to_string()),
                                Err(error) => Err(error.to_string()),
                            },
                        );
                    }
                    Request::Delete(reply) => {
                        let _ = reply.send(match cx.update(|cx| cx.delete_credentials(name)) {
                            Ok(task) => task.await.map_err(|error| error.to_string()),
                            Err(error) => Err(error.to_string()),
                        });
                    }
                }
            }
        })
        .detach();
        Self(sender)
    }

    /// These wait for the main thread, so only worker threads may call them.
    pub fn read(&self, name: &'static str) -> Result<Option<Vec<u8>>, String> {
        self.ask(name, Request::Read)
    }

    pub fn write(&self, name: &'static str, secret: Vec<u8>) -> Result<(), String> {
        self.ask(name, |reply| Request::Write(secret, reply))
    }

    pub fn delete(&self, name: &'static str) -> Result<(), String> {
        self.ask(name, Request::Delete)
    }

    fn ask<T>(
        &self,
        name: &'static str,
        request: impl FnOnce(oneshot::Sender<Result<T, String>>) -> Request,
    ) -> Result<T, String> {
        let (reply, answer) = oneshot::channel();
        self.0
            .send((name, request(reply)))
            .map_err(|error| error.to_string())?;
        answer.blocking_recv().map_err(|error| error.to_string())?
    }
}
