#define _POSIX_C_SOURCE 200809L

#include <errno.h>           // errno, EINTR, error codes
#include <fcntl.h>           // open(), O_RDWR, O_NONBLOCK
#include <glob.h>            // glob(), globfree(): find /dev/video* devices
#include <poll.h>            // poll(): wait for a camera frame
#include <stdlib.h>          // malloc(), calloc(), free()
#include <string.h>          // memset(): clear camera settings
#include <sys/ioctl.h>       // ioctl(): configure the camera
#include <sys/mman.h>        // mmap(), munmap(): access camera buffers
#include <time.h>            // struct timespec, used by videodev2.h
#include <linux/videodev2.h> // Video4Linux2 (V4L2) camera interface
#include <unistd.h>          // close()

#include "capture.h" // capture(), Bytes, image dimensions

/*
 * Send a camera control request, retrying if interrupted by a signal.
 */
static int camera_ioctl(int camera, unsigned long request, void *argument) {
  int result;
  do {
    result = ioctl(camera, request, argument);
  } while (result == -1 && errno == EINTR);
  return result;
}

/*
 * Find and open a webcam that supports streaming YUYV frames.
 */
static int open_camera(void) {
  glob_t devices;
  memset(&devices, 0, sizeof(devices));
  int found = glob("/dev/video[0-9]*", 0, NULL, &devices);
  if (found != 0) {
    globfree(&devices);
    errno = found == GLOB_NOSPACE ? ENOMEM : ENODEV;
    return -1;
  }

  int error = ENOTSUP;
  for (size_t i = 0; i < devices.gl_pathc; ++i) {
    int camera = open(devices.gl_pathv[i], O_RDWR | O_NONBLOCK);
    if (camera == -1) {
      error = errno;
      continue;
    }

    // A webcam can expose several nodes, including metadata-only nodes.
    struct v4l2_capability capabilities;
    memset(&capabilities, 0, sizeof(capabilities));
    if (camera_ioctl(camera, VIDIOC_QUERYCAP, &capabilities) == 0) {
      unsigned int caps = capabilities.capabilities;
      if (caps & V4L2_CAP_DEVICE_CAPS)
        caps = capabilities.device_caps;
      if ((caps & V4L2_CAP_VIDEO_CAPTURE) && (caps & V4L2_CAP_STREAMING)) {
        struct v4l2_fmtdesc format;
        memset(&format, 0, sizeof(format));
        format.type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
        while (camera_ioctl(camera, VIDIOC_ENUM_FMT, &format) == 0) {
          if (format.pixelformat == V4L2_PIX_FMT_YUYV) {
            globfree(&devices);
            return camera;
          }
          ++format.index;
        }
      }
    }
    close(camera);
  }
  globfree(&devices);
  errno = error;
  return -1;
}

/*
 * Set up camera buffers and read a frame into 64x64 grayscale pixels.
 */
static int read_camera(Camera *camera, Bytes *image) {
  enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;

  // YUYV stores brightness in every other byte; no color decoder is needed.
  // The driver can adjust the requested dimensions, so use its returned format.
  struct v4l2_format format;
  memset(&format, 0, sizeof(format));
  format.type = type;
  format.fmt.pix.width = 640;
  format.fmt.pix.height = 480;
  format.fmt.pix.pixelformat = V4L2_PIX_FMT_YUYV;
  format.fmt.pix.field = V4L2_FIELD_NONE;
  if (camera_ioctl(camera->descriptor, VIDIOC_S_FMT, &format) == -1)
    return -1;
  if (format.fmt.pix.pixelformat != V4L2_PIX_FMT_YUYV ||
      format.fmt.pix.width < IMAGE_WIDTH ||
      format.fmt.pix.height < IMAGE_HEIGHT) {
    errno = ENOTSUP;
    return -1;
  }
  size_t stride = format.fmt.pix.bytesperline;
  size_t width = format.fmt.pix.width, height = format.fmt.pix.height;
  if (stride < width * 2) {
    errno = EPROTO;
    return -1;
  }

  // Ask the driver for buffers, map them, then queue them to receive frames.
  struct v4l2_requestbuffers request;
  memset(&request, 0, sizeof(request));
  request.count = 2;
  request.type = type;
  request.memory = V4L2_MEMORY_MMAP;
  if (camera_ioctl(camera->descriptor, VIDIOC_REQBUFS, &request) == -1)
    return -1;
  if (request.count == 0) {
    errno = ENOMEM;
    return -1;
  }
  camera->buffers = calloc(request.count, sizeof(*camera->buffers));
  if (camera->buffers == NULL)
    return -1;
  for (unsigned int i = 0; i < request.count; ++i) {
    struct v4l2_buffer buffer;
    memset(&buffer, 0, sizeof(buffer));
    buffer.type = type;
    buffer.memory = V4L2_MEMORY_MMAP;
    buffer.index = i;
    if (camera_ioctl(camera->descriptor, VIDIOC_QUERYBUF, &buffer) == -1)
      return -1;
    void *data = mmap(NULL, buffer.length, PROT_READ | PROT_WRITE, MAP_SHARED,
                      camera->descriptor, buffer.m.offset);
    if (data == MAP_FAILED)
      return -1;
    camera->buffers[i].data = data;
    camera->buffers[i].size = buffer.length;
    ++camera->mapped;
    if (camera_ioctl(camera->descriptor, VIDIOC_QBUF, &buffer) == -1)
      return -1;
  }
  if (camera_ioctl(camera->descriptor, VIDIOC_STREAMON, &type) == -1)
    return -1;
  camera->streaming = 1;

  // Discard the first few frames so the webcam's exposure can settle.
  for (int frame = 0; frame < 8; ++frame) {
    struct pollfd ready;
    ready.fd = camera->descriptor;
    ready.events = POLLIN;
    ready.revents = 0;
    int available;
    do {
      available = poll(&ready, 1, 2000);
    } while (available == -1 && errno == EINTR);
    if (available == -1)
      return -1;
    if (available == 0 || !(ready.revents & POLLIN)) {
      errno = available == 0 ? ETIMEDOUT : EIO;
      return -1;
    }

    struct v4l2_buffer buffer;
    memset(&buffer, 0, sizeof(buffer));
    buffer.type = type;
    buffer.memory = V4L2_MEMORY_MMAP;
    if (camera_ioctl(camera->descriptor, VIDIOC_DQBUF, &buffer) == -1) {
      if (errno == EAGAIN) {
        --frame;
        continue;
      }
      return -1;
    }
    size_t frame_size = (height - 1) * stride + width * 2;
    if (buffer.index >= camera->mapped ||
        (buffer.flags & V4L2_BUF_FLAG_ERROR) || buffer.bytesused < frame_size ||
        buffer.bytesused > camera->buffers[buffer.index].size) {
      errno = EIO;
      return -1;
    }

    if (frame == 7) {
      image->data = malloc(IMAGE_SIZE);
      if (image->data == NULL)
        return -1;

      // Center-crop to a square, then sample it into 64x64 grayscale pixels.
      size_t side = width < height ? width : height;
      size_t left = (width - side) / 2, top = (height - side) / 2;
      const unsigned char *source = camera->buffers[buffer.index].data;
      for (size_t y = 0; y < IMAGE_HEIGHT; ++y) {
        size_t row = top + y * side / IMAGE_HEIGHT;
        for (size_t x = 0; x < IMAGE_WIDTH; ++x) {
          size_t column = left + x * side / IMAGE_WIDTH;
          unsigned int gray = source[row * stride + column * 2];
          // Standard YUYV brightness is 16..235; expand it to 0..255.
          if (format.fmt.pix.quantization != V4L2_QUANTIZATION_FULL_RANGE) {
            if (gray <= 16)
              gray = 0;
            else if (gray >= 235)
              gray = 255;
            else
              gray = ((gray - 16) * 255 + 109) / 219;
          }
          image->data[y * IMAGE_WIDTH + x] = (unsigned char)gray;
        }
      }
      image->size = IMAGE_SIZE;
    } else if (camera_ioctl(camera->descriptor, VIDIOC_QBUF, &buffer) == -1) {
      return -1;
    }
  }
  return 0;
}

/*
 * Capture a picture and release the camera and its mapped buffers.
 * The caller frees the returned image data after use.
 */
int capture(Bytes *image) {

  if (image == NULL) { // If no image object
    errno = EINVAL;
    return -1;
  }
  image->data = NULL;
  image->size = 0;

  Camera camera;
  camera.descriptor = open_camera();
  if (camera.descriptor == -1)
    return -1;
  camera.buffers = NULL;
  camera.mapped = 0;
  camera.streaming = 0;

  int result = read_camera(&camera, image);
  int error = errno;

  // Release the camera after either success or failure.
  enum v4l2_buf_type type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
  if (camera.streaming)
    camera_ioctl(camera.descriptor, VIDIOC_STREAMOFF, &type);
  for (unsigned int i = 0; i < camera.mapped; ++i)
    munmap(camera.buffers[i].data, camera.buffers[i].size);
  free(camera.buffers);
  close(camera.descriptor);
  if (result == -1) {
    free(image->data);
    image->data = NULL;
    image->size = 0;
    errno = error;
  }
  return result;
}
