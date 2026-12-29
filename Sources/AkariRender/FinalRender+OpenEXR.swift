/* -----------------------------------------------------------------
 * :: :  A  K  A  R  I  :                                         ::
 * -----------------------------------------------------------------
 * Redistribution  and  use  in  source  and  binary  forms, with or
 * without  modification,  are permitted provided that the following
 * conditions are met:
 *
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 *
 * 2. Redistributions  in  binary  form  must  reproduce  the  above
 *    copyright  notice,  this  list of conditions and the following
 *    disclaimer   in   the  documentation  and/or  other  materials
 *    provided with the distribution.
 *
 * 3. Neither the name of  the copyright holder nor the names of its
 *    contributors  may  be  used  to  endorse  or  promote products
 *    derived  from  this  software  without  specific prior written
 *    permission.
 *
 * THIS   SOFTWARE   IS   PROVIDED  BY  THE  COPYRIGHT  HOLDERS  AND
 * CONTRIBUTORS  "AS  IS"  AND  ANY  EXPRESS  OR IMPLIED WARRANTIES,
 * INCLUDING,   BUT  NOT  LIMITED  TO,  THE  IMPLIED  WARRANTIES  OF
 * MERCHANTABILITY   AND   FITNESS  FOR  A  PARTICULAR  PURPOSE  ARE
 * DISCLAIMED.   IN   NO   EVENT   SHALL  THE  COPYRIGHT  HOLDER  OR
 * CONTRIBUTORS  BE  LIABLE  FOR  ANY  DIRECT, INDIRECT, INCIDENTAL,
 * SPECIAL,  EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
 * LIMITED  TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF
 * USE,  DATA,  OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED
 * AND  ON  ANY  THEORY  OF  LIABILITY,  WHETHER IN CONTRACT, STRICT
 * LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN
 * ANY  WAY  OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 *
 *                               Copyright (C) 2026 Wabi Foundation.
 *                                              All rights reserved.
 * -----------------------------------------------------------------
 *  . x x x . o o o . x x x . : : : .    o  x  o    . : : : .
 * ----------------------------------------------------------------- */

import AkariCore
import Foundation
import OpenEXR

public extension Akari.FinalRender
{
  /// Writes the scene linear pixels of a frame as a scanline openexr image with rec 709 primaries. Sixteen bits are
  /// written as half floats and thirty two bits as full floats.
  static func writeEXR(_ frame: Frame,
                       to url: URL,
                       color: ColorMode = .rgba,
                       depth: ColorDepth = .sixteen) throws
  {
    guard let linear = frame.linear, linear.count == frame.width * frame.height * 4
    else { throw OutputError.encode(url) }

    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)

    let width = frame.width
    let height = frame.height
    let names = switch color
    {
      case .bw: ["Y"]
      case .rgb: [
          "R",
          "G",
          "B",
        ]
      case .rgba: [
          "R",
          "G",
          "B",
          "A",
        ]
    }
    let pixels = channels(linear,
                          color: color)
    let stride = names.count * MemoryLayout<Float>.size

    var context: exr_context_t?
    try check(exr_start_write(&context,
                              url.path,
                              EXR_INTERMEDIATE_TEMP_FILE,
                              nil), url)

    // finishing a context that has not written every line removes the temporary file and leaves the old one alone
    var finished = false
    defer { if !finished { _ = exr_finish(&context) } }

    var part: Int32 = 0
    try check(exr_add_part(context,
                           nil,
                           EXR_STORAGE_SCANLINE,
                           &part), url)
    try check(exr_initialize_required_attr_simple(context,
                                                  part,
                                                  Int32(width),
                                                  Int32(height),
                                                  EXR_COMPRESSION_ZIP), url)

    // akari shades in linear light with the rec 709 primaries and a d65 white
    var primaries = exr_attr_chromaticities_t(red_x: 0.64,
                                              red_y: 0.33,
                                              green_x: 0.30,
                                              green_y: 0.60,
                                              blue_x: 0.15,
                                              blue_y: 0.06,
                                              white_x: 0.3127,
                                              white_y: 0.3290)
    try check(exr_attr_set_chromaticities(context,
                                          part,
                                          "chromaticities",
                                          &primaries), url)

    let stored = depth == .thirtyTwo ? EXR_PIXEL_FLOAT : EXR_PIXEL_HALF
    for name in names
    {
      try check(exr_add_channel(context,
                                part,
                                name,
                                stored,
                                EXR_PERCEPTUALLY_LOGARITHMIC,
                                1,
                                1), url)
    }
    try check(exr_write_header(context), url)

    var lines: Int32 = 1
    try check(exr_get_scanlines_per_chunk(context, part, &lines), url)

    try pixels.withUnsafeBytes
    { bytes in
      guard let base = bytes.baseAddress?.assumingMemoryBound(to: UInt8.self) else { throw OutputError.encode(url) }

      var encoder = exr_encode_pipeline_t()
      var started = false
      var routed = false
      defer { if started { _ = exr_encoding_destroy(context, &encoder) } }

      for y in Swift.stride(from: 0,
                            to: height,
                            by: Int(max(lines, 1)))
      {
        var chunk = exr_chunk_info_t()
        try check(exr_write_scanline_chunk_info(context,
                                                part,
                                                Int32(y),
                                                &chunk), url)
        if started
        {
          try check(exr_encoding_update(context,
                                        part,
                                        &chunk,
                                        &encoder), url)
        }
        else
        {
          try check(exr_encoding_initialize(context,
                                            part,
                                            &chunk,
                                            &encoder), url)
          started = true
        }

        // each channel reads its own component out of the interleaved floats, from the first line of the chunk
        for c in 0 ..< Int(encoder.channel_count)
        {
          let name = String(cString: encoder.channels[c].channel_name)
          guard let component = names.firstIndex(of: name) else { throw OutputError.encode(url) }

          encoder.channels[c].user_bytes_per_element = Int16(MemoryLayout<Float>.size)
          encoder.channels[c].user_data_type = UInt16(EXR_PIXEL_FLOAT.rawValue)
          encoder.channels[c].user_pixel_stride = Int32(stride)
          encoder.channels[c].user_line_stride = Int32(stride * width)
          encoder.channels[c].encode_from_ptr = base + Int(chunk.start_y) * stride * width + component * MemoryLayout<Float>.size
        }

        if !routed
        {
          try check(exr_encoding_choose_default_routines(context, part, &encoder), url)
          routed = true
        }
        try check(exr_encoding_run(context, part, &encoder), url)
      }
    }

    finished = true
    try check(exr_finish(&context), url)
  }

  /// Returns the frame as interleaved floats with the components that the color mode keeps. A black and white image
  /// keeps the luminance and an opaque image has an alpha of one.
  private static func channels(_ rgba: [Float],
                               color: ColorMode) -> [Float]
  {
    switch color
    {
      case .rgba:
        var out = rgba
        for i in Swift.stride(from: 3,
                              to: out.count,
                              by: 4)
        {
          out[i] = 1
        }
        return out
      case .rgb:
        var out = [Float]()
        out.reserveCapacity(rgba.count / 4 * 3)
        for i in Swift.stride(from: 0,
                              to: rgba.count,
                              by: 4)
        {
          out.append(rgba[i])
          out.append(rgba[i + 1])
          out.append(rgba[i + 2])
        }
        return out
      case .bw:
        return Swift.stride(from: 0,
                            to: rgba.count,
                            by: 4).map
        { i in
          0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2]
        }
    }
  }

  /// Throws when an openexr call failed, naming the file and the reason openexr gives.
  private static func check(_ result: exr_result_t,
                            _ url: URL) throws
  {
    guard result != exr_result_t(EXR_ERR_SUCCESS.rawValue) else { return }

    throw OutputError.exr(url, String(cString: exr_get_default_error_message(result)))
  }
}
