use std::process::Command;

#[test]
fn headless_play_prints_spectrum() {
    let dir = tempfile::tempdir().unwrap();
    let wav = dir.path().join("tone.wav");
    ulm_audio::write_sine_wav(&wav, 22_050, 0.25, 880.0).unwrap();

    let bin = env!("CARGO_BIN_EXE_ulm");
    let output = Command::new(bin)
        .args([
            "play",
            wav.to_str().unwrap(),
            "--headless",
            "--preset",
            "Rock",
            "--seconds",
            "0.2",
        ])
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&output.stdout);
    let stderr = String::from_utf8_lossy(&output.stderr);
    assert!(output.status.success(), "cli failed: {stderr}\n{stdout}");
    assert!(stdout.contains("eq=on"), "{stdout}");
    assert!(stdout.contains('|'), "{stdout}");
    assert!(stdout.contains("headless done"), "{stdout}");
}
