//! Finds the WebView2 runtime that Windows keeps up to date, as Microsoft's loader does, so
//! that the gem ships no loader library. Every application built with that loader calls the
//! same entry point of the runtime.
use std::{ffi::c_void, path::PathBuf};
use webview2_com::{
    CoreWebView2EnvironmentOptions, CreateCoreWebView2EnvironmentCompletedHandler,
    Microsoft::Web::WebView2::Win32::{
        ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, ICoreWebView2Environment,
        ICoreWebView2EnvironmentOptions,
    },
};
use windows::{
    Win32::{
        Foundation::{CloseHandle, ERROR_INVALID_PARAMETER, HMODULE},
        System::{
            LibraryLoader::{GetProcAddress, LoadLibraryW},
            Registry::{
                HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, RRF_RT_REG_SZ, RRF_SUBKEY_WOW6432KEY,
                RegGetValueW,
            },
            Threading::{OpenProcess, PROCESS_QUERY_LIMITED_INFORMATION},
        },
    },
    core::{HRESULT, HSTRING, Interface, PCWSTR, s, w},
};

/// The first version with every interface used here.
const OLDEST: &str = "120.0.2210.55";
const MISSING: &str = "web views need the Microsoft Edge WebView2 runtime";

#[cfg(target_arch = "x86_64")]
const ARCHITECTURE: &str = "x64";
#[cfg(target_arch = "aarch64")]
const ARCHITECTURE: &str = "arm64";

type Create = unsafe extern "system" fn(
    check_running: i32,
    kind: i32,
    data: PCWSTR,
    options: *mut c_void,
    done: *mut c_void,
) -> HRESULT;

fn library() -> Option<HMODULE> {
    [HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER]
        .into_iter()
        .find_map(|root| {
            let mut folder = [0u16; 1024];
            let mut size = size_of_val(&folder) as u32;
            // SAFETY: size is the length of folder in bytes, and the value ends with a NUL.
            unsafe {
                RegGetValueW(
                    root,
                    w!(
                        r"Software\Microsoft\EdgeUpdate\ClientState\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"
                    ),
                    w!("EBWebView"),
                    RRF_RT_REG_SZ | RRF_SUBKEY_WOW6432KEY,
                    None,
                    Some(folder.as_mut_ptr().cast()),
                    Some(&mut size),
                )
                .ok()
                .ok()?;
            }
            let length = folder.iter().position(|unit| *unit == 0)?;
            let path = PathBuf::from(String::from_utf16(&folder[..length]).ok()?);
            if !path.is_absolute() {
                return None;
            }
            let path = path
                .join("EBWebView")
                .join(ARCHITECTURE)
                .join("EmbeddedBrowserWebView.dll");
            // SAFETY: This is the library of the installed runtime. It stays loaded.
            unsafe { LoadLibraryW(&HSTRING::from(path.as_path())) }.ok()
        })
}

pub fn create(
    data: &std::path::Path,
    done: impl FnOnce(Result<ICoreWebView2Environment, String>) + 'static,
) -> Result<(), String> {
    let library = library().ok_or(MISSING)?;
    // SAFETY: The entry point has had this type since the first release of the runtime.
    let create: Create = unsafe {
        std::mem::transmute(
            GetProcAddress(library, s!("CreateWebViewEnvironmentWithOptionsInternal"))
                .ok_or(MISSING)?,
        )
    };
    let options = CoreWebView2EnvironmentOptions::default();
    // SAFETY: Nothing else uses the new options yet.
    unsafe { options.set_target_compatible_browser_version(OLDEST.into()) };
    let options: ICoreWebView2EnvironmentOptions = options.into();
    let done: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler =
        CreateCoreWebView2EnvironmentCompletedHandler::create(Box::new(
            move |result, environment| {
                done(
                    result
                        .map_err(|error| reason(&error))
                        .and_then(|()| environment.ok_or_else(|| MISSING.into())),
                );
                Ok(())
            },
        ));
    // SAFETY: The runtime keeps its own references to the options and the handler.
    unsafe {
        create(
            1,
            0,
            PCWSTR(HSTRING::from(data).as_ptr()),
            options.as_raw(),
            done.as_raw(),
        )
    }
    .ok()
    .map_err(|error| reason(&error))
}

/// The browser can end before it removes a private profile. What stays holds no cookies, but
/// it would pile up, so remove what programs that are gone left behind.
pub fn sweep(data: &std::path::Path) {
    // Nothing to do before the first run, and a directory in use can wait for the next one.
    let Ok(entries) = std::fs::read_dir(data.join("EBWebView")) else {
        return;
    };
    for entry in entries.flatten() {
        let owner = entry
            .file_name()
            .to_str()
            .and_then(|name| name.strip_prefix("WV2Profile_private-"))
            .and_then(|name| name.split_once('-'))
            .and_then(|(process, _)| process.parse().ok());
        if owner.is_some_and(|process| !running(process)) {
            let _ = std::fs::remove_dir_all(entry.path());
        }
    }
}

fn running(process: u32) -> bool {
    // SAFETY: The handle is closed once. Only a process that does not exist is an invalid
    // parameter; one that refuses to be opened is running.
    unsafe {
        match OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, process) {
            Ok(handle) => {
                let _ = CloseHandle(handle);
                true
            }
            Err(error) => error.code() != ERROR_INVALID_PARAMETER.to_hresult(),
        }
    }
}

pub fn reason(error: &windows::core::Error) -> String {
    format!("WebView2: {} ({:#010x})", error.message(), error.code().0)
}
