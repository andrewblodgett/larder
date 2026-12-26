#ifndef RUNNER_WINDOW_SIZE_H_
#define RUNNER_WINDOW_SIZE_H_

#include <gtk/gtk.h>

// The window's size, kept between runs in window.ini beside the library.
typedef struct {
  int width, height;  // while floating
  gboolean maximized;
} WindowSize;

// As it was when Larder last ran, made to fit the screens there are now, or
// the size a first window gets.
WindowSize window_size_load();

void window_size_save(const WindowSize* size);

#endif  // RUNNER_WINDOW_SIZE_H_
