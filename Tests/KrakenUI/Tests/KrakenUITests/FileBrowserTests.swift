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
import Testing

/// Opens and saves scenes with Kraken's own file browser.
@Suite(.serialized)
struct FileBrowserTests
{
  private let opening = "Open Scene"
  private let saving = "Save Scene As"

  /// Opens a scene from a folder that holds another scene, a picture and a folder with one more scene.
  private func work(_ body: (KrakenApp, URL) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "Fuzz")
    defer { app.quit() }

    let folder = app.stage.deletingLastPathComponent()
    let inner = folder.appendingPathComponent("Inner")
    try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: app.stage, to: folder.appendingPathComponent("Other.usda"))
    try FileManager.default.copyItem(at: app.stage, to: inner.appendingPathComponent("Deep.usda"))
    try Data("not a scene".utf8).write(to: folder.appendingPathComponent("Notes.txt"))
    try body(app, folder)
  }

  /// Asks for the browser with the keyboard and goes on working in it.
  private func browse(_ app: KrakenApp,
                      _ title: String) throws
  {
    app.window = nil
    try title == opening
      ? app.key("o", 31, holding: ["command"])
      : app.key("s", 1, holding: [
        "command",
        "shift",
      ])
    #expect(try app.until { app.isOpen(title) }, "\(title) opens")
    app.window = title
  }

  private func center(_ app: KrakenApp,
                      _ text: String) throws -> CGPoint
  {
    guard let frame = try app.wait(for: { try app.label(text) }) else { throw Failure("no \"\(text)\" is showing") }

    return CGPoint(x: frame.midX, y: frame.midY)
  }

  private func scene(_ app: KrakenApp) throws -> String
  {
    try URL(fileURLWithPath: app.info("hello")["scene"] as? String ?? "").lastPathComponent
  }

  @Test
  func aPickedSceneOpens() throws
  {
    try work
    { app, _ in
      try browse(app, opening)
      #expect(try app.label("Notes.txt") == nil, "only scenes and folders show")

      try app.press("Other.usda")
      try app.press("Open")
      #expect(try app.until { !app.isOpen(opening) }, "the browser goes away")
      #expect(try app.until(10) { try scene(app) == "Other.usda" })
    }
  }

  @Test
  func foldersOpenAndGoBack() throws
  {
    try work
    { app, _ in
      try browse(app, opening)
      try app.click(center(app, "Inner"), times: 2)
      #expect(try app.until { try app.label("Deep.usda") != nil }, "a double click goes in")
      #expect(try app.label("Other.usda") == nil)

      try app.open(tab: "Back")
      #expect(try app.until { try app.label("Other.usda") != nil }, "and Back comes out again")

      try app.press("Cancel")
      #expect(try app.until { !app.isOpen(opening) })
      app.window = nil
      #expect(try scene(app) == "Fuzz.usda", "cancel leaves the scene alone")
    }
  }

  @Test
  func theNamesAreDrawn() throws
  {
    try work
    { app, _ in
      try browse(app, opening)
      guard let row = try app.wait(for: { try app.label("Other.usda") }) else { throw Failure("the file isn't listed") }

      // the name starts at the left of its row
      let name = CGPoint(x: row.minX + 24, y: row.midY)
      let picture = try app.picture()
      #expect(try picture.contrast(around: app.pictured(name), radius: 6) > 0.2, "the name is there to read")
    }
  }

  @Test
  func theSideSearchesStartFolded() throws
  {
    try work
    { app, _ in
      try browse(app, opening)
      #expect(try app.tip("Invert the Search") == nil, "no search shows at first")

      try app.press("System Search")
      #expect(try app.until { try app.tip("Invert the Search") != nil }, "the triangle unfolds it")
    }
  }

  @Test
  func aNewNameSavesACopy() throws
  {
    try work
    { app, folder in
      try browse(app, saving)
      try app.open(tab: "Next Number")
      #expect(try app.until { try app.label("Fuzz1.usda") != nil }, "plus counts the name up")

      try app.press("Save As")
      let made = folder.appendingPathComponent("Fuzz1.usda")
      #expect(try app.until { !app.isOpen(saving) })
      #expect(try app.until { FileManager.default.fileExists(atPath: made.path) })
    }
  }

  @Test
  func aTakenNameAsksBeforeItIsWrittenOver() throws
  {
    try work
    { app, folder in
      let other = folder.appendingPathComponent("Other.usda")
      let before = try FileManager.default.attributesOfItem(atPath: other.path)[.modificationDate] as? Date

      try browse(app, saving)
      try app.press("Other.usda")
      try app.press("Save As")
      #expect(try app.until { try app.label("Overwrite") != nil }, "the button says what it will do")
      let after = try FileManager.default.attributesOfItem(atPath: other.path)[.modificationDate] as? Date
      #expect(before == after, "one press leaves the file alone")

      try app.press("Overwrite")
      #expect(try app.until { !app.isOpen(saving) })
    }
  }

  @Test
  func aSceneDroppedOnTheDockClosesTheSplash() throws
  {
    try work
    { app, folder in
      #expect(try app.call("ui.splash", ["show": true]) as? Bool == true)

      try app.call("ui.open", ["paths": [folder.appendingPathComponent("Other.usda").path]])
      #expect(try app.until(10) { try scene(app) == "Other.usda" })
      #expect(try app.call("ui.splash") as? Bool == false)
    }
  }
}
