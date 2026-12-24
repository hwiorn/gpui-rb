// GPUI can finish opening a window after a sibling has already closed.
#[derive(Debug, PartialEq)]
pub enum Next {
    Wait,
    CloseAll,
    Stop,
}

pub struct Shutdown {
    opening: usize,
    draining: bool,
    stopped: bool,
    quitting: bool,
    resident: bool,
    error: Option<String>,
}

impl Shutdown {
    pub fn new(opening: usize) -> Self {
        Self {
            opening,
            draining: false,
            stopped: false,
            quitting: false,
            resident: false,
            error: None,
        }
    }

    pub fn opening(&mut self) -> Result<(), String> {
        if self.stopped || self.quitting || self.failed() {
            return Err("cannot open a window during shutdown".into());
        }
        self.opening = self
            .opening
            .checked_add(1)
            .ok_or("too many pending windows")?;
        Ok(())
    }

    pub fn opened(&mut self, result: Result<(), String>) {
        self.opening -= 1;
        if let Err(message) = result {
            self.fail(message);
        }
    }

    /// Close every window, then stop.
    pub fn quit(&mut self) {
        self.quitting = true;
    }

    pub fn quitting(&self) -> bool {
        self.quitting
    }

    /// Whether to keep running without windows.
    pub fn stay(&mut self, resident: bool) {
        self.resident = resident;
    }

    pub fn fail(&mut self, message: String) {
        self.error.get_or_insert(message);
    }

    pub fn failed(&self) -> bool {
        self.error.is_some()
    }

    pub fn next(&mut self, live: usize) -> Next {
        if self.stopped || self.opening != 0 {
            return Next::Wait;
        }
        let ending = self.failed() || self.quitting;
        if live == 0 {
            if self.resident && !ending {
                return Next::Wait;
            }
            self.stopped = true;
            return Next::Stop;
        }
        if ending && !self.draining {
            self.draining = true;
            return Next::CloseAll;
        }
        Next::Wait
    }

    pub fn take_error(&mut self) -> Option<String> {
        self.error.take()
    }
}
