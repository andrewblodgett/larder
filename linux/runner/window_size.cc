#include "window_size.h"

static const int kFirstWidth = 1200, kFirstHeight = 800;

static const char* kGroup = "window";

static gchar* file_path() {
  return g_build_filename(g_get_user_data_dir(), "larder", "window.ini", nullptr);
}

// The largest screen's size: a window saved on a big monitor since unplugged
// would otherwise open with its edges out of reach. FALSE if it is not known.
static gboolean largest_screen(int* width, int* height) {
  GdkDisplay* display = gdk_display_get_default();
  *width = *height = 0;
  for (int i = 0; i < gdk_display_get_n_monitors(display); i++) {
    GdkRectangle area;
    gdk_monitor_get_workarea(gdk_display_get_monitor(display, i), &area);
    *width = MAX(*width, area.width);
    *height = MAX(*height, area.height);
  }
  return *width > 0 && *height > 0;
}

WindowSize window_size_load() {
  WindowSize size = {kFirstWidth, kFirstHeight, FALSE};
  g_autofree gchar* path = file_path();
  g_autoptr(GKeyFile) file = g_key_file_new();
  if (g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr)) {
    int width = g_key_file_get_integer(file, kGroup, "width", nullptr);
    int height = g_key_file_get_integer(file, kGroup, "height", nullptr);
    if (width > 0 && height > 0) {
      size.width = width;
      size.height = height;
    }
    size.maximized = g_key_file_get_boolean(file, kGroup, "maximized", nullptr);
  }
  int widest, tallest;
  if (largest_screen(&widest, &tallest)) {
    size.width = MIN(size.width, widest);
    size.height = MIN(size.height, tallest);
  }
  return size;
}

void window_size_save(const WindowSize* size) {
  g_autoptr(GKeyFile) file = g_key_file_new();
  g_key_file_set_integer(file, kGroup, "width", size->width);
  g_key_file_set_integer(file, kGroup, "height", size->height);
  g_key_file_set_boolean(file, kGroup, "maximized", size->maximized);
  g_autofree gchar* path = file_path();
  g_autoptr(GError) error = nullptr;
  if (!g_key_file_save_to_file(file, path, &error)) {
    g_warning("The window's size could not be saved: %s", error->message);
  }
}
