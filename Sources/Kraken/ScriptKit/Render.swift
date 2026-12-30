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

import Foundation

/// A final render of one frame of a scene file. A Kraken of its own renders it in the background, so the open scene
/// and its settings stay as they are.
public struct Render: Sendable
{
  /// The scene file.
  public var scene: String
  /// The camera prim to look through. Without one, the scene's own render settings choose it.
  public var camera: String?
  public var frame: Int
  public var width: Int
  public var height: Int
  /// The samples per pixel.
  public var samples: Int
  /// Where to keep what the render prints. Without one it is thrown away once the frame is written.
  public var log: String?

  public init(_ scene: String,
              camera: String? = nil,
              frame: Int = 1,
              width: Int = 1920,
              height: Int = 1080,
              samples: Int = 64,
              log: String? = nil)
  {
    self.scene = scene
    self.camera = camera
    self.frame = frame
    self.width = width
    self.height = height
    self.samples = samples
    self.log = log
  }

  /// Renders the frame, waits for it, and writes it to a PNG or EXR file, whichever the path ends in.
  @discardableResult
  public func save(to path: String) throws -> Picture
  {
    let files = FileManager.default
    let format = (path as NSString).pathExtension.lowercased()
    guard format == "png" || format == "exr"
    else
    {
      throw KrakenError(operation: "render", message: "a render is saved as .png or .exr, not \(path)")
    }

    // The frame is written to a folder of its own first, so a render that fails never leaves half a file behind.
    let folder = files.temporaryDirectory.appendingPathComponent("kraken-render-\(UUID().uuidString)")
    try files.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: folder) }

    let log = log.map { URL(fileURLWithPath: $0) } ?? folder.appendingPathComponent("log.txt")
    try files.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
    files.createFile(atPath: log.path, contents: nil)
    let output = try FileHandle(forWritingTo: log)
    let process = Process()
    process.executableURL = URL(fileURLWithPath: Kraken.executable)
    process.arguments = [
      "--background",
      "--usd",
      scene,
      "--render-output",
      folder.appendingPathComponent("frame_####").path,
      "--render-format",
      format,
      "--resolution",
      "\(width)x\(height)",
      "--samples",
      "\(samples)",
      "--render-frame",
      "\(frame)",
    ] + (camera.map
    {
      [
        "--camera",
        $0,
      ]
    } ?? [])
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = output
    try process.run()
    process.waitUntilExit()
    try output.close()

    let written = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .first { $0.pathExtension.lowercased() == format }
    guard process.terminationStatus == 0, let written
    else
    {
      let said = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").suffix(5)
      throw KrakenError(operation: "render",
                        message: "couldn't render \(scene)\n\(said.joined(separator: "\n"))")
    }

    let target = URL(fileURLWithPath: path)
    try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }
    try files.moveItem(at: written, to: target)
    return try Picture(target.path)
  }
}
