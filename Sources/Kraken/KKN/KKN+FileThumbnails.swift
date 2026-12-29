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

#if os(macOS)
  import AppKit
  import ImageIO

  extension Kraken
  {
    /// The small pictures the file browser shows files with, read in the background as they come into view.
    ///
    /// A picture shows itself. A scene shows the picture that ships beside it, or the one the asset browser rendered,
    /// and is never opened only to be looked at, since a scene can be a whole film shot.
    @MainActor
    final class FileThumbnails
    {
      static let shared = FileThumbnails()

      private nonisolated static let size = 512

      private let pictures = NSCache<NSString, NSImage>()
      private var waiting: Set<String> = []
      private var missing: Set<String> = []
      private let readers = OperationQueue()

      private init()
      {
        pictures.countLimit = 600
        readers.maxConcurrentOperationCount = 4
        readers.qualityOfService = .userInitiated
      }

      /// The picture of a file, or nil when it has none yet. `then` runs once one that was still to be read is in.
      func picture(of item: FileItem,
                   then: @escaping @MainActor () -> Void) -> NSImage?
      {
        guard item.kind == .picture || item.kind == .scene else { return nil }

        let key = "\(item.url.path) \(item.date.timeIntervalSince1970)"
        if let picture = pictures.object(forKey: key as NSString) { return picture }
        guard !missing.contains(key), waiting.insert(key).inserted else { return nil }

        readers.addOperation
        {
          let file = item.kind == .picture ? item.url : AssetScan.picture(of: item.url).map { URL(fileURLWithPath: $0) }
          let picture = file.flatMap(Self.read)

          DispatchQueue.main.async
          {
            self.waiting.remove(key)
            if let picture
            {
              self.pictures.setObject(NSImage(cgImage: picture, size: .zero), forKey: key as NSString)
              then()
            }
            else { self.missing.insert(key) }
          }
        }
        return nil
      }

      /// Forgets what is still to be read, for a folder that is no longer being looked at.
      func letGo()
      {
        readers.cancelAllOperations()
        waiting = []
      }

      private nonisolated static func read(_ file: URL) -> CGImage?
      {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }

        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: size,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      }
    }
  }
#endif
