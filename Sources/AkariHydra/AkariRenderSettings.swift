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
import AkariRender

/// The C callback that a setting is reported through, with a key, a label, a kind code, three numbers and text.
public typealias SettingCallback = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, Int32, UnsafePointer<Double>?,
                                                   UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void

private func activeEngine(_ raw: UnsafeMutableRawPointer?) -> Akari.RenderEngine?
{
  guard let raw else { return nil }
  return Unmanaged<Akari.RenderEngine>.fromOpaque(raw).takeUnretainedValue()
}

/// Hands one setting value to C++ as its kind code, three numbers and text.
private func report(_ key: String,
                    _ name: String,
                    _ value: Akari.RenderEngine.HydraSetting.Value,
                    _ cb: SettingCallback,
                    _ ctx: UnsafeMutableRawPointer?)
{
  let parts = value.parts
  let numbers = [
    parts.numbers.x,
    parts.numbers.y,
    parts.numbers.z,
  ]

  key.withCString
  { key in
    name.withCString
    { name in
      parts.text.withCString
      { text in
        numbers.withUnsafeBufferPointer { cb(key, name, parts.kind, $0.baseAddress, text, ctx) }
      }
    }
  }
}

/// Reads the value that C++ hands over as its kind code, three numbers and text.
private func value(_ kind: Int32,
                   _ numbers: UnsafePointer<Double>?,
                   _ text: UnsafePointer<CChar>?) -> Akari.RenderEngine.HydraSetting.Value
{
  let xyz = numbers.map { SIMD3($0[0], $0[1], $0[2]) } ?? .zero
  return Akari.RenderEngine.HydraSetting.Value(kind: kind,
                                               numbers: xyz,
                                               text: text.map { String(cString: $0) } ?? "")
}

/// Reports every setting with the value the engine draws with now as its default, so Hydra pushing the defaults back
/// changes nothing.
@_cdecl("AKRenderEngineSettingDescriptors")
public func AKRenderEngineSettingDescriptors(_ engine: UnsafeMutableRawPointer?,
                                             _ cb: SettingCallback,
                                             _ ctx: UnsafeMutableRawPointer?)
{
  guard let engine = activeEngine(engine) else { return }
  let live = engine.settings
  for setting in Akari.RenderEngine.HydraSetting.all
  {
    // Hydra hosts only edit flags, numbers and text, so a color or a point is left for the stage to author.
    let value = setting.get(live)
    if case .vector = value { continue }

    report(setting.key,
           setting.name,
           value,
           cb,
           ctx)
  }
}

@_cdecl("AKRenderEngineGetSetting")
public func AKRenderEngineGetSetting(_ engine: UnsafeMutableRawPointer?,
                                     _ key: UnsafePointer<CChar>?,
                                     _ cb: SettingCallback,
                                     _ ctx: UnsafeMutableRawPointer?) -> Bool
{
  guard let engine = activeEngine(engine), let key else { return false }
  let name = String(cString: key)
  guard let value = engine.hydraSetting(name) else { return false }

  report(name,
         name,
         value,
         cb,
         ctx)
  return true
}

@_cdecl("AKRenderEngineSetSetting")
public func AKRenderEngineSetSetting(_ engine: UnsafeMutableRawPointer?,
                                     _ key: UnsafePointer<CChar>?,
                                     _ kind: Int32,
                                     _ numbers: UnsafePointer<Double>?,
                                     _ text: UnsafePointer<CChar>?) -> Bool
{
  guard let engine = activeEngine(engine), let key else { return false }
  return engine.setHydraSetting(String(cString: key), value(kind, numbers, text))
}

/// Takes every Akari setting that the active render settings prim authors, for hosts that reach the stage only through
/// Hydra. A count of zero clears them, for a prim that is no longer active.
@_cdecl("AKRenderEngineSetStageSettings")
public func AKRenderEngineSetStageSettings(_ engine: UnsafeMutableRawPointer?,
                                           _ count: Int32,
                                           _ keys: UnsafePointer<UnsafePointer<CChar>?>?,
                                           _ kinds: UnsafePointer<Int32>?,
                                           _ numbers: UnsafePointer<Double>?,
                                           _ texts: UnsafePointer<UnsafePointer<CChar>?>?)
{
  guard let engine = activeEngine(engine) else { return }

  var values: [String: Akari.RenderEngine.HydraSetting.Value] = [:]
  if let keys, let kinds, let numbers, let texts
  {
    for i in 0 ..< Int(max(count, 0))
    {
      guard let key = keys[i] else { continue }
      values[String(cString: key)] = value(kinds[i], numbers + 3 * i, texts[i])
    }
  }

  engine.hydraWorld = Akari.StageWorld(values)
}
