//! WebKitGTK, found at run time so that the gem needs it only where web views are shown.
//! Every object is an untyped pointer; the types of the remaining arguments follow the C
//! headers of WebKitGTK 2.42, GTK 3.24 and libsoup 3.
use std::ffi::{c_char, c_double, c_int, c_long, c_uint, c_void};

pub type Ptr = *mut c_void;
pub type Text = *const c_char;
pub type Done = unsafe extern "C" fn(Ptr, Ptr, Ptr);

const LIBRARY: &str = "libwebkit2gtk-4.1.so.0";

macro_rules! api {
    ($(fn $name:ident $args:tt $(-> $ret:ty)?;)*) => {
        pub struct Api { $(pub $name: unsafe extern "C" fn $args $(-> $ret)?,)* }

        impl Api {
            fn find(library: &libloading::os::unix::Library) -> Result<Self, libloading::Error> {
                // SAFETY: The declared types match the C headers of these libraries.
                unsafe { Ok(Self { $($name: *library.get(concat!(stringify!($name), "\0").as_bytes())?,)* }) }
            }
        }
    };
}

api! {
    fn g_free(Ptr);
    fn g_strdup(Text) -> *mut c_char;
    fn g_error_free(*mut GError);
    fn g_quark_to_string(c_uint) -> Text;
    fn g_idle_add_full(c_int, unsafe extern "C" fn(Ptr) -> c_int, Ptr, Option<unsafe extern "C" fn(Ptr)>) -> c_uint;
    fn g_list_free_full(*mut GList, unsafe extern "C" fn(Ptr));
    fn g_date_time_new_from_unix_utc(i64) -> Ptr;
    fn g_date_time_to_unix(Ptr) -> i64;
    fn g_date_time_unref(Ptr);
    fn g_object_ref(Ptr) -> Ptr;
    fn g_object_unref(Ptr);
    fn g_object_new(usize, Text, ...) -> Ptr;
    fn g_object_set_data_full(Ptr, Text, Ptr, unsafe extern "C" fn(Ptr));
    fn g_object_get_data(Ptr, Text) -> Ptr;
    fn g_signal_connect_data(Ptr, Text, *const c_void, Ptr, unsafe extern "C" fn(Ptr, Ptr), c_int) -> usize;
    fn g_signal_emit_by_name(Ptr, Text, ...);
    fn g_type_query(usize, *mut TypeQuery);
    fn g_type_register_static_simple(usize, Text, c_uint, Option<unsafe extern "C" fn(Ptr, Ptr)>, c_uint, Option<unsafe extern "C" fn(Ptr, Ptr)>, c_uint) -> usize;
    fn g_type_name_from_instance(Ptr) -> Text;
    fn gtk_disable_setlocale();
    fn gtk_init_check(*mut c_int, *mut *mut *mut c_char) -> c_int;
    fn gtk_main();
    fn gtk_offscreen_window_new() -> Ptr;
    fn gtk_offscreen_window_get_surface(Ptr) -> Ptr;
    fn gtk_container_add(Ptr, Ptr);
    fn gtk_widget_show_all(Ptr);
    fn gtk_widget_destroy(Ptr);
    fn gtk_widget_set_size_request(Ptr, c_int, c_int);
    fn gtk_widget_get_window(Ptr) -> Ptr;
    fn gtk_widget_get_scale_factor(Ptr) -> c_int;
    fn gtk_widget_grab_focus(Ptr);
    fn gtk_widget_event(Ptr, Ptr) -> c_int;
    fn gtk_widget_send_focus_change(Ptr, Ptr) -> c_int;
    fn gtk_clipboard_get(usize) -> Ptr;
    fn gtk_clipboard_set_text(Ptr, Text, c_int);
    fn gtk_clipboard_clear(Ptr);
    fn gtk_clipboard_request_text(Ptr, unsafe extern "C" fn(Ptr, Text, Ptr), Ptr);
    fn gdk_atom_intern(Text, c_int) -> usize;
    fn gdk_display_get_default() -> Ptr;
    fn gdk_display_get_default_seat(Ptr) -> Ptr;
    fn gdk_seat_get_pointer(Ptr) -> Ptr;
    fn gdk_seat_get_keyboard(Ptr) -> Ptr;
    fn gdk_event_new(c_int) -> Ptr;
    fn gdk_event_free(Ptr);
    fn gdk_event_set_device(Ptr, Ptr);
    fn gdk_unicode_to_keyval(c_uint) -> c_uint;
    fn gdk_keymap_get_for_display(Ptr) -> Ptr;
    fn gdk_keymap_get_entries_for_keyval(Ptr, c_uint, *mut *mut KeymapKey, *mut c_int) -> c_int;
    fn cairo_image_surface_create(c_int, c_int, c_int) -> Ptr;
    fn cairo_image_surface_get_data(Ptr) -> *mut u8;
    fn cairo_image_surface_get_stride(Ptr) -> c_int;
    fn cairo_surface_set_device_scale(Ptr, c_double, c_double);
    fn cairo_surface_flush(Ptr);
    fn cairo_surface_status(Ptr) -> c_int;
    fn cairo_surface_destroy(Ptr);
    fn cairo_create(Ptr) -> Ptr;
    fn cairo_set_source_surface(Ptr, Ptr, c_double, c_double);
    fn cairo_paint(Ptr);
    fn cairo_destroy(Ptr);
    fn soup_cookie_new(Text, Text, Text, Text, c_int) -> Ptr;
    fn soup_cookie_free(Ptr);
    fn soup_cookie_get_name(Ptr) -> Text;
    fn soup_cookie_get_value(Ptr) -> Text;
    fn soup_cookie_get_domain(Ptr) -> Text;
    fn soup_cookie_get_path(Ptr) -> Text;
    fn soup_cookie_get_expires(Ptr) -> Ptr;
    fn soup_cookie_get_secure(Ptr) -> c_int;
    fn soup_cookie_get_http_only(Ptr) -> c_int;
    fn soup_cookie_get_same_site_policy(Ptr) -> c_int;
    fn soup_cookie_set_expires(Ptr, Ptr);
    fn soup_cookie_set_secure(Ptr, c_int);
    fn soup_cookie_set_http_only(Ptr, c_int);
    fn soup_cookie_set_same_site_policy(Ptr, c_int);
    fn jsc_value_to_json(Ptr, c_uint) -> *mut c_char;
    fn jsc_value_is_undefined(Ptr) -> c_int;
    fn jsc_value_is_number(Ptr) -> c_int;
    fn jsc_value_to_double(Ptr) -> c_double;
    fn webkit_web_view_get_type() -> usize;
    fn webkit_input_method_context_get_type() -> usize;
    fn webkit_website_data_manager_new(Text, ...) -> Ptr;
    fn webkit_website_data_manager_new_ephemeral() -> Ptr;
    fn webkit_website_data_manager_clear(Ptr, c_uint, i64, Ptr, Done, Ptr);
    fn webkit_website_data_manager_clear_finish(Ptr, Ptr, *mut *mut GError) -> c_int;
    fn webkit_web_context_new_with_website_data_manager(Ptr) -> Ptr;
    fn webkit_web_context_get_website_data_manager(Ptr) -> Ptr;
    fn webkit_web_context_get_cookie_manager(Ptr) -> Ptr;
    fn webkit_cookie_manager_set_persistent_storage(Ptr, Text, c_int);
    fn webkit_cookie_manager_get_all_cookies(Ptr, Ptr, Done, Ptr);
    fn webkit_cookie_manager_get_all_cookies_finish(Ptr, Ptr, *mut *mut GError) -> *mut GList;
    fn webkit_cookie_manager_add_cookie(Ptr, Ptr, Ptr, Done, Ptr);
    fn webkit_cookie_manager_add_cookie_finish(Ptr, Ptr, *mut *mut GError) -> c_int;
    fn webkit_cookie_manager_delete_cookie(Ptr, Ptr, Ptr, Done, Ptr);
    fn webkit_cookie_manager_delete_cookie_finish(Ptr, Ptr, *mut *mut GError) -> c_int;
    fn webkit_web_view_get_context(Ptr) -> Ptr;
    fn webkit_web_view_get_settings(Ptr) -> Ptr;
    fn webkit_settings_set_hardware_acceleration_policy(Ptr, c_int);
    fn webkit_settings_set_javascript_can_open_windows_automatically(Ptr, c_int);
    fn webkit_web_view_get_user_content_manager(Ptr) -> Ptr;
    fn webkit_user_content_manager_register_script_message_handler_in_world(Ptr, Text, Text) -> c_int;
    fn webkit_user_content_manager_add_script(Ptr, Ptr);
    fn webkit_user_script_new(Text, c_int, c_int, *const Text, *const Text) -> Ptr;
    fn webkit_user_script_new_for_world(Text, c_int, c_int, Text, *const Text, *const Text) -> Ptr;
    fn webkit_user_script_unref(Ptr);
    fn webkit_javascript_result_get_js_value(Ptr) -> Ptr;
    fn webkit_web_view_set_input_method_context(Ptr, Ptr);
    fn webkit_web_view_set_zoom_level(Ptr, c_double);
    fn webkit_web_view_load_uri(Ptr, Text);
    fn webkit_web_view_load_html(Ptr, Text, Text);
    fn webkit_web_view_load_request(Ptr, Ptr);
    fn webkit_web_view_go_back(Ptr);
    fn webkit_web_view_go_forward(Ptr);
    fn webkit_web_view_reload(Ptr);
    fn webkit_web_view_stop_loading(Ptr);
    fn webkit_web_view_can_go_back(Ptr) -> c_int;
    fn webkit_web_view_can_go_forward(Ptr) -> c_int;
    fn webkit_web_view_is_loading(Ptr) -> c_int;
    fn webkit_web_view_get_uri(Ptr) -> Text;
    fn webkit_web_view_get_title(Ptr) -> Text;
    fn webkit_web_view_get_estimated_load_progress(Ptr) -> c_double;
    fn webkit_web_view_execute_editing_command(Ptr, Text);
    fn webkit_web_view_evaluate_javascript(Ptr, Text, c_long, Text, Text, Ptr, Done, Ptr);
    fn webkit_web_view_evaluate_javascript_finish(Ptr, Ptr, *mut *mut GError) -> Ptr;
    fn webkit_policy_decision_use(Ptr);
    fn webkit_policy_decision_ignore(Ptr);
    fn webkit_navigation_policy_decision_get_navigation_action(Ptr) -> Ptr;
    fn webkit_navigation_action_get_navigation_type(Ptr) -> c_int;
    fn webkit_navigation_action_get_request(Ptr) -> Ptr;
    fn webkit_response_policy_decision_is_main_frame_main_resource(Ptr) -> c_int;
    fn webkit_response_policy_decision_is_mime_type_supported(Ptr) -> c_int;
    fn webkit_response_policy_decision_get_request(Ptr) -> Ptr;
    fn webkit_uri_request_get_uri(Ptr) -> Text;
    fn webkit_script_dialog_ref(Ptr) -> Ptr;
    fn webkit_script_dialog_unref(Ptr);
    fn webkit_script_dialog_close(Ptr);
    fn webkit_script_dialog_get_dialog_type(Ptr) -> c_int;
    fn webkit_script_dialog_get_message(Ptr) -> Text;
    fn webkit_script_dialog_confirm_set_confirmed(Ptr, c_int);
    fn webkit_file_chooser_request_get_select_multiple(Ptr) -> c_int;
    fn webkit_file_chooser_request_select_files(Ptr, *const Text);
    fn webkit_file_chooser_request_cancel(Ptr);
    fn webkit_download_cancel(Ptr);
    fn webkit_permission_request_deny(Ptr);
    fn webkit_option_menu_get_n_items(Ptr) -> c_uint;
    fn webkit_option_menu_get_item(Ptr, c_uint) -> Ptr;
    fn webkit_option_menu_activate_item(Ptr, c_uint);
    fn webkit_option_menu_close(Ptr);
    fn webkit_option_menu_item_get_label(Ptr) -> Text;
    fn webkit_option_menu_item_is_enabled(Ptr) -> c_int;
    fn webkit_option_menu_item_is_group_label(Ptr) -> c_int;
    fn webkit_option_menu_item_is_selected(Ptr) -> c_int;
    fn webkit_hit_test_result_context_is_link(Ptr) -> c_int;
    fn webkit_hit_test_result_context_is_editable(Ptr) -> c_int;
    fn webkit_hit_test_result_context_is_selection(Ptr) -> c_int;
}

#[repr(C)]
pub struct GError {
    pub domain: c_uint,
    pub code: c_int,
    pub message: *mut c_char,
}

#[repr(C)]
pub struct GList {
    pub data: Ptr,
    pub next: *mut GList,
    pub prev: *mut GList,
}

#[repr(C)]
#[derive(Default)]
pub struct TypeQuery {
    pub kind: usize,
    pub name: usize,
    pub class_size: c_uint,
    pub instance_size: c_uint,
}

#[repr(C)]
pub struct KeymapKey {
    pub keycode: c_uint,
    pub group: c_int,
    pub level: c_int,
}

#[repr(C)]
pub struct Rectangle {
    pub x: c_int,
    pub y: c_int,
    pub width: c_int,
    pub height: c_int,
}

pub fn load() -> Result<(Api, Option<unsafe extern "C" fn(Ptr)>), String> {
    use libloading::os::unix::{Library, RTLD_NOW};
    // SAFETY: The system's own WebKitGTK runs no code that could break this process on load.
    let library = unsafe { Library::open(Some(LIBRARY), RTLD_NOW) }
        .map_err(|_| "web views need WebKitGTK 4.1 (libwebkit2gtk-4.1)".to_string())?;
    let api =
        Api::find(&library).map_err(|_| "web views need WebKitGTK 2.42 or newer".to_string())?;
    // Only a GTK with X11 support has this one.
    // SAFETY: It takes a GdkDisplay.
    let trap = unsafe { library.get(b"gdk_x11_display_error_trap_push\0") }
        .ok()
        .map(|symbol| *symbol);
    // GTK cannot be unloaded.
    std::mem::forget(library);
    Ok((api, trap))
}
