#[path = "../src/navigation.rs"]
mod navigation;
#[path = "../src/shutdown.rs"]
mod shutdown;

use shutdown::{Next, Shutdown};

#[test]
fn pending_child_can_outlive_owner_without_quitting_the_app() {
    let mut state = Shutdown::new(1);
    state.opened(Ok(()));
    state.opening().unwrap();
    assert_eq!(state.next(0), Next::Wait);
    state.opened(Ok(()));
    assert_eq!(state.next(1), Next::Wait);
    assert_eq!(state.next(0), Next::Stop);
    assert!(state.opening().is_err());
}

#[test]
fn waits_for_all_callbacks_before_stopping() {
    let mut state = Shutdown::new(2);
    state.opened(Ok(()));
    assert_eq!(state.next(0), Next::Wait);
    state.opened(Ok(()));
    assert_eq!(state.next(2), Next::Wait);
    assert_eq!(state.next(1), Next::Wait);
    assert_eq!(state.next(0), Next::Stop);
    assert_eq!(state.next(0), Next::Wait);
}

#[test]
fn callback_error_drains_all_peers_and_preserves_first_failure() {
    let mut state = Shutdown::new(0);
    state.fail("edit".into());
    assert!(state.failed());
    assert_eq!(state.next(3), Next::CloseAll);
    state.fail("close".into());
    assert_eq!(state.next(1), Next::Wait);
    assert_eq!(state.next(0), Next::Stop);
    assert_eq!(state.take_error().as_deref(), Some("edit"));
}

#[test]
fn opening_failure_includes_late_window_in_drain() {
    let mut state = Shutdown::new(3);
    state.opened(Ok(()));
    state.opened(Err("failed to open".into()));
    assert_eq!(state.next(1), Next::Wait);
    state.opened(Ok(()));
    assert_eq!(state.next(2), Next::CloseAll);
    assert_eq!(state.next(0), Next::Stop);
    assert_eq!(state.take_error().as_deref(), Some("failed to open"));
}

#[test]
fn all_openings_fail_without_close_callbacks() {
    let mut state = Shutdown::new(1);
    state.opened(Err("open".into()));
    assert_eq!(state.next(0), Next::Stop);
    assert_eq!(state.take_error().as_deref(), Some("open"));
}

#[test]
fn a_resident_app_outlives_its_windows_until_it_quits_or_fails() {
    let mut state = Shutdown::new(1);
    state.opened(Ok(()));
    state.stay(true);
    assert_eq!(state.next(0), Next::Wait);
    state.opening().unwrap();
    state.opened(Ok(()));
    state.quit();
    assert!(state.opening().is_err());
    assert_eq!(state.next(2), Next::CloseAll);
    assert_eq!(state.next(1), Next::Wait);
    assert_eq!(state.next(0), Next::Stop);
    assert_eq!(state.take_error(), None);

    let mut state = Shutdown::new(0);
    state.stay(true);
    state.fail("reopen".into());
    assert_eq!(state.next(0), Next::Stop);
}

#[path = "../src/divider.rs"]
mod divider;

#[test]
fn divider_retains_grab_offset_and_clamps_without_accumulating_rounding_error() {
    for grab in [0., 2.5, 5.875] {
        let down = 250. + 110. + grab;
        let anchor = divider::Anchor::new(110, down);
        assert_eq!(anchor.position(down, 60, 234), 110);
        assert_eq!(anchor.position(down + 4., 60, 234), 114);
        assert_eq!(anchor.position(down - 4., 60, 234), 106);
        assert_eq!(anchor.position(down - 200., 60, 234), 60);
        assert_eq!(anchor.position(down + 200., 60, 234), 234);
        assert_eq!(anchor.position(down + 1.25, 60, 234), 111);
    }
}
