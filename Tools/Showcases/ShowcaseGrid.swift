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

// Renders every showcase of the asset library, compares each frame with the last accepted one, and lays them out in
// one grid with the wabi orca in the corner. It is the regression test for how Akari looks.
//
//   Kraken -b -S Tools/Showcases/ShowcaseGrid.swift                      render them all
//   Kraken -b -S Tools/Showcases/ShowcaseGrid.swift -- Orca Caustic      render only the ones whose names hold these words
//   Kraken -b -S Tools/Showcases/ShowcaseGrid.swift -- --accept          make the rendered frames the new reference
//
// The frames, the reference and the grid land in the Renders folder beside this script. The first run has nothing to
// compare with, so its frames become the reference. The script fails when a frame changed or didn't render.

import Kraken

struct Showcase
{
  var name: String
  var scene: String
  var camera: String?
  var frame = 1
}

let folder = URL(fileURLWithPath: Kraken.scriptPath).deletingLastPathComponent()
let library = Kraken.assetLibrary + "/Showcases/"
let frames = folder.appendingPathComponent("Renders/Frames")
let reference = folder.appendingPathComponent("Renders/Reference")
let gridFile = folder.appendingPathComponent("Renders/AkariShowcases.png")

/// The grid, row by row.
let showcases = [
  Showcase(name: "Hall",
           scene: folder.path + "/HallShot.usda",
           camera: "/World/Shot"),
  Showcase(name: "Castle", scene: library + "SplashScreens/SplashScreen.usda"),
  Showcase(name: "Gallery",
           scene: library + "Interiors/GalleryShowcase.usdc",
           frame: 60),
  Showcase(name: "Diorama", scene: library + "Interiors/FurnishedDioramaShowcase.usda"),
  Showcase(name: "Caustic",
           scene: library + "Lighting/CausticShowcase.usda",
           frame: 60),
  Showcase(name: "Reflection",
           scene: library + "Lighting/ReflectionShowcase.usda",
           camera: "/World/Camera"),
  Showcase(name: "PurpleGlass", scene: library + "Materials/PurpleGlass.usda"),
  Showcase(name: "Lens", scene: library + "Camera/LensShowcase.usda"),
  Showcase(name: "Atmosphere",
           scene: library + "Sky/AtmosphereShowcase.usda",
           camera: "/World/Cameras/Ground"),
  Showcase(name: "Dew",
           scene: library + "Materials/DewShowcase.usdc",
           frame: 70),
  Showcase(name: "Saber", scene: library + "Lighting/SaberShowcase.usda"),
  Showcase(name: "Probe",
           scene: library + "Lighting/ProbeShowcase.usda",
           frame: 60),
  Showcase(name: "Modifiers", scene: library + "Modeling/ModifierStack.usda"),
  Showcase(name: "MotionBlur",
           scene: library + "Camera/MotionBlurShowcase.usda",
           frame: 12),
  Showcase(name: "AreaLight", scene: library + "Lighting/AreaLightShowcase.usda"),
  Showcase(name: "Orca",
           scene: library + "Lighting/OrcaShowcase.usdc",
           camera: "/World/Cams/Shot",
           frame: 82),
]

func file(_ showcase: Showcase,
          in folder: URL) -> URL
{
  folder.appendingPathComponent(showcase.name + ".png")
}

/// Copies a rendered frame over its reference.
func accept(_ showcase: Showcase) throws
{
  let from = file(showcase, in: frames)
  let to = file(showcase, in: reference)
  guard FileManager.default.fileExists(atPath: from.path) else { return }

  try FileManager.default.createDirectory(at: reference, withIntermediateDirectories: true)
  if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: to) }
  try FileManager.default.copyItem(at: from, to: to)
}

/// Renders a showcase and tells how it compares with its reference. Returns whether it still looks the same.
func check(_ showcase: Showcase) throws -> Bool
{
  let start = Date()
  let render = Render(showcase.scene,
                      camera: showcase.camera,
                      frame: showcase.frame)
  let picture = try render.save(to: file(showcase, in: frames).path)
  let time = "\(Int(Date().timeIntervalSince(start))) s"
  guard picture.peak > 8
  else
  {
    print("\(showcase.name): rendered black, \(time)")
    return false
  }

  let last = file(showcase, in: reference)
  guard FileManager.default.fileExists(atPath: last.path)
  else
  {
    try accept(showcase)
    print("\(showcase.name): first reference, \(time)")
    return true
  }

  let difference = try picture.difference(from: Picture(last.path))
  let share = String(format: "%.2f%%", difference.changed * 100)
  let same = difference.changed < 0.001
  print("\(showcase.name): \(same ? "same" : "CHANGED"), \(share) of the pixels moved, \(time)")
  return same
}

/// Lays the frames out four in a row and puts the orca in the bottom right corner.
func layOut() throws
{
  let columns = 4
  let width = 960
  let height = 540
  let rows = (showcases.count + columns - 1) / columns
  let grid = Picture(width: columns * width,
                     height: rows * height,
                     color: [0, 0, 0, 1])
  for (place, showcase) in showcases.enumerated()
  {
    let frame = file(showcase, in: frames)
    guard FileManager.default.fileExists(atPath: frame.path) else { continue }

    try grid.draw(Picture(frame.path),
                  x: place % columns * width,
                  y: place / columns * height,
                  width: width,
                  height: height)
  }

  // The mark keeps its size and margins relative to a frame 1920 pixels wide.
  let orca = try Picture(folder.path + "/Orca.png").trimmed().tinted([1, 1, 1])
  let scale = Double(grid.width) / 1920
  let tall = Int(126 * scale)
  let wide = orca.width * tall / orca.height
  grid.draw(orca,
            x: grid.width - wide - Int(25 * scale),
            y: grid.height - tall - Int(28 * scale),
            width: wide,
            height: tall,
            opacity: 0.55)
  try grid.save(to: gridFile.path)
}

let words = Kraken.arguments.filter { !$0.hasPrefix("--") }.map { $0.lowercased() }
let chosen = showcases.filter
{ showcase in
  words.isEmpty || words.contains { showcase.name.lowercased().contains($0) }
}

if Kraken.arguments.contains("--accept")
{
  try chosen.forEach(accept)
  print("the rendered frames are the new reference")
  exit(0)
}

var changed: [String] = []
for (place, showcase) in chosen.enumerated()
{
  Kraken.status("Rendering \(showcase.name), \(place + 1) of \(chosen.count)")
  do
  {
    if try !check(showcase) { changed.append(showcase.name) }
  }
  catch
  {
    print("\(showcase.name): \(error)")
    changed.append(showcase.name)
  }
}

try layOut()
print("grid saved to \(gridFile.path)")
if !changed.isEmpty
{
  print("look at \(changed.joined(separator: ", ")), then run with --accept if they are right")
  exit(1)
}
