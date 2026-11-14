#include <zlib.h>
#include <stdint.h>
#include <string.h>

// ZIP deflate uses a raw stream. Require exactly the authenticated-by-CRC size,
// complete stream termination, and no hidden trailing compressed bytes.
static inline int sandbox_inflate(const uint8_t *input, unsigned inputSize,
                                  uint8_t *output, unsigned outputSize) {
  z_stream stream;
  memset(&stream, 0, sizeof(stream));
  stream.next_in = (Bytef *)input;
  stream.avail_in = inputSize;
  stream.next_out = output;
  stream.avail_out = outputSize == 0 ? 1 : outputSize;
  int result = inflateInit2(&stream, -MAX_WBITS);
  if (result != Z_OK) return result;
  result = inflate(&stream, Z_FINISH);
  int valid = result == Z_STREAM_END && stream.total_out == outputSize &&
              stream.total_in == inputSize;
  inflateEnd(&stream);
  return valid ? Z_OK : Z_DATA_ERROR;
}
static inline uint32_t sandbox_crc32(const uint8_t *input, unsigned size) {
  return (uint32_t)crc32(0, input, size);
}
