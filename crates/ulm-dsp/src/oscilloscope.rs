//! Oscilloscope tap: a short mono history for the compact waveform view.

/// Fixed-length mono sample history.
#[derive(Clone, Debug)]
pub struct Oscilloscope {
    ring: Vec<f32>,
    write: usize,
    filled: usize,
}

impl Oscilloscope {
    /// Create a scope that remembers `len` mono samples.
    pub fn new(len: usize) -> Self {
        let len = len.max(1);
        Self {
            ring: vec![0.0; len],
            write: 0,
            filled: 0,
        }
    }

    /// History length.
    pub fn len(&self) -> usize {
        self.ring.len()
    }

    /// Always false; length is at least 1.
    pub fn is_empty(&self) -> bool {
        false
    }

    /// Push interleaved frames, mixing to mono.
    pub fn push_interleaved(&mut self, samples: &[f32], channels: usize) {
        if channels == 0 {
            return;
        }
        for frame in samples.chunks_exact(channels) {
            let mono = frame.iter().copied().sum::<f32>() / channels as f32;
            self.ring[self.write] = mono;
            self.write = (self.write + 1) % self.ring.len();
            self.filled = (self.filled + 1).min(self.ring.len());
        }
    }

    /// Copy the latest samples in chronological order, values typically in `-1..=1`.
    pub fn snapshot(&self) -> Vec<f32> {
        let n = self.ring.len();
        let mut out = vec![0.0; n];
        if self.filled < n {
            let start = n - self.filled;
            out[start..start + self.filled].copy_from_slice(&self.ring[..self.filled]);
        } else {
            for (i, slot) in out.iter_mut().enumerate() {
                *slot = self.ring[(self.write + i) % n];
            }
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_is_chronological() {
        let mut scope = Oscilloscope::new(4);
        scope.push_interleaved(&[0.1, 0.2, 0.3, 0.4, 0.5], 1);
        let snap = scope.snapshot();
        assert_eq!(snap, vec![0.2, 0.3, 0.4, 0.5]);
    }

    #[test]
    fn mixes_stereo() {
        let mut scope = Oscilloscope::new(2);
        scope.push_interleaved(&[1.0, -1.0, 0.5, 0.5], 2);
        assert_eq!(scope.snapshot(), vec![0.0, 0.5]);
    }
}
