#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <limits.h>
#include <unistd.h>

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)


// --- Linux system tray (GtkStatusIcon; works on Cinnamon/X11) ---
// The Dart lifecycle hides the window on minimize/close-to-tray; this
// icon is how the user brings it back or quits (quit goes through Dart
// so the core/system proxy shut down cleanly).
static GtkWindow* tray_window = nullptr;
static FlMethodChannel* tray_channel = nullptr;

static gchar* tray_icon_path() {
  char exe[PATH_MAX];
  ssize_t len = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
  if (len <= 0) return nullptr;
  exe[len] = '\0';
  g_autofree gchar* dir = g_path_get_dirname(exe);
  return g_build_filename(dir, "notdev-vpn.png", nullptr);
}

static void tray_show_window() {
  if (tray_window == nullptr) return;
  gtk_window_present(tray_window);
}

static void tray_activate_cb(GtkStatusIcon* icon, gpointer data) {
  if (tray_window != nullptr && gtk_widget_get_visible(GTK_WIDGET(tray_window))) {
    gtk_widget_hide(GTK_WIDGET(tray_window));
  } else {
    tray_show_window();
  }
}

static void tray_menu_open_cb(GtkMenuItem* item, gpointer data) {
  tray_show_window();
}

static void tray_menu_quit_cb(GtkMenuItem* item, gpointer data) {
  if (tray_channel != nullptr) {
    fl_method_channel_invoke_method(tray_channel, "exit", nullptr, nullptr,
                                    nullptr, nullptr);
  }
}

static void tray_popup_menu_cb(GtkStatusIcon* icon, guint button,
                               guint activate_time, gpointer data) {
  GtkWidget* menu = gtk_menu_new();
  GtkWidget* open_item = gtk_menu_item_new_with_label("Open NotDev VPN");
  g_signal_connect(open_item, "activate", G_CALLBACK(tray_menu_open_cb), nullptr);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), open_item);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
  GtkWidget* quit_item = gtk_menu_item_new_with_label("Quit");
  g_signal_connect(quit_item, "activate", G_CALLBACK(tray_menu_quit_cb), nullptr);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit_item);
  gtk_widget_show_all(menu);
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  gtk_menu_popup(GTK_MENU(menu), nullptr, nullptr,
                 gtk_status_icon_position_menu, icon, button, activate_time);
  G_GNUC_END_IGNORE_DEPRECATIONS
}

static void setup_linux_tray(GtkWindow* window, FlView* view) {
  tray_window = window;
  g_autofree gchar* icon_path = tray_icon_path();
  if (icon_path != nullptr) {
    gtk_window_set_icon_from_file(window, icon_path, nullptr);
  }
  tray_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "notdev/linux_tray",
      FL_METHOD_CODEC(fl_standard_method_codec_new()));
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  GtkStatusIcon* icon = icon_path != nullptr
      ? gtk_status_icon_new_from_file(icon_path)
      : gtk_status_icon_new_from_icon_name("notdev-vpn");
  gtk_status_icon_set_tooltip_text(icon, "NotDev VPN");
  gtk_status_icon_set_visible(icon, TRUE);
  g_signal_connect(icon, "activate", G_CALLBACK(tray_activate_cb), nullptr);
  g_signal_connect(icon, "popup-menu", G_CALLBACK(tray_popup_menu_cb), nullptr);
  G_GNUC_END_IGNORE_DEPRECATIONS
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 680, 656);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "NotDev VPN");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  setup_linux_tray(window, view);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
