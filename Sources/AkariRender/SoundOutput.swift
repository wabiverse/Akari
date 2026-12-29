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

#if canImport(AVFAudio) && os(macOS)
  import AkariCore
  import AVFAudio
  import CoreAudio
  import Foundation

  public extension Akari
  {
    /// The output that the system plays through.
    ///
    /// A new sound engine picks a speaker by itself when the system's output is a group of several devices, so every
    /// engine is put on the system's output by hand.
    enum SoundOutput
    {
      private static let system = AudioObjectID(kAudioObjectSystemObject)

      private static var address: AudioObjectPropertyAddress
      {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
      }

      /// The device that is chosen as the output in the system's settings.
      public static var current: AudioDeviceID?
      {
        var address = address
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(system,
                                                &address,
                                                0,
                                                nil,
                                                &size,
                                                &device)

        return status == noErr && device != kAudioObjectUnknown ? device : nil
      }

      /// Puts an engine on the system's output. It has to be done before anything in the engine is connected.
      public static func use(_ engine: AVAudioEngine)
      {
        guard let device = current else { return }

        let output = engine.outputNode.auAudioUnit
        if output.deviceID != device { try? output.setDeviceID(device) }
      }

      /// Calls back on a queue whenever another output is chosen, for as long as the watch is held.
      public final class Watch: @unchecked Sendable
      {
        private let queue: DispatchQueue
        private let changed: AudioObjectPropertyListenerBlock

        public init(on queue: DispatchQueue,
                    _ body: @escaping @Sendable () -> Void)
        {
          self.queue = queue
          changed = { _, _ in body() }
          var address = SoundOutput.address
          AudioObjectAddPropertyListenerBlock(SoundOutput.system,
                                              &address,
                                              queue,
                                              changed)
        }

        deinit
        {
          var address = SoundOutput.address
          AudioObjectRemovePropertyListenerBlock(SoundOutput.system,
                                                 &address,
                                                 queue,
                                                 changed)
        }
      }
    }
  }
#endif
