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
import Kraken

// Fits the wayfarer's walks and runs by hand in the Retarget panel, and checks the panel as it goes. Files are dropped
// into the viewport, menus are opened and picked from, sliders are dragged, numbers and names are typed, and every one
// is read back. The results and the character go into .build/ui-test.
//
//   Kraken --script-socket -S RetargetPanelTest.swift -- <character .usdc> <library 1 .glb> <folder of .bvh> [clip ...]

guard Kraken.arguments.count >= 3 else { fatalError("needs a character, a library and a folder of bvh files") }

let character = URL(fileURLWithPath: Kraken.arguments[0])
let library = Kraken.arguments[1]
let captured = Kraken.arguments[2]
let only = Set(Kraken.arguments.dropFirst(3))
let folder = URL(fileURLWithPath: Kraken.scriptPath).deletingLastPathComponent()
  .appendingPathComponent("../../.build/ui-test").standardizedFileURL
let scene = folder.appendingPathComponent(character.lastPathComponent)
let hero = "/" + character.deletingPathExtension().lastPathComponent

// MARK: results

var lines: [String] = []
var failures = 0

func note(_ line: String)
{
  print(line)
  lines.append(line)
  try? lines.joined(separator: "\n").write(to: folder.appendingPathComponent("results.txt"),
                                           atomically: true,
                                           encoding: .utf8)
}

@discardableResult
func check(_ passed: Bool,
           _ what: String) -> Bool
{
  if !passed { failures += 1 }
  note((passed ? "pass  " : "FAIL  ") + what)
  return passed
}

@discardableResult
func call(_ operation: String,
          _ arguments: [String: Any] = [:]) -> Any?
{
  do { return try Kraken.call(operation, arguments) }
  catch
  {
    failures += 1
    note("FAIL  \(operation) \(arguments): \(error)")
    return nil
  }
}

func wait(_ seconds: Double)
{
  Thread.sleep(forTimeInterval: seconds)
}

func until(_ seconds: Double,
           _ test: () -> Bool) -> Bool
{
  let end = Date().addingTimeInterval(seconds)
  while Date() < end
  {
    if test() { return true }
    wait(0.15)
  }
  return test()
}

func stop() -> Never
{
  hand("hide")
  note("\nstopped, \(failures) failed")
  Kraken.status("The panel test stopped, see .build/ui-test/results.txt")
  exit(1)
}

// MARK: hand

func hand(_ what: String,
          _ arguments: [String: Any] = [:])
{
  call("ui.hand", arguments.merging(["do": what]) { $1 })
}

func click(_ x: Double,
           _ y: Double)
{
  hand("click", [
    "to": [
      x,
      y,
    ],
    "seconds": 0.2,
  ])
  wait(0.12)
}

let codes: [Character: Int] = [
  "a": 0,
  "s": 1,
  "d": 2,
  "f": 3,
  "h": 4,
  "g": 5,
  "z": 6,
  "x": 7,
  "c": 8,
  "v": 9,
  "b": 11,
  "q": 12,
  "w": 13,
  "e": 14,
  "r": 15,
  "y": 16,
  "t": 17,
  "1": 18,
  "2": 19,
  "3": 20,
  "4": 21,
  "6": 22,
  "5": 23,
  "9": 25,
  "7": 26,
  "-": 27,
  "8": 28,
  "0": 29,
  "o": 31,
  "u": 32,
  "i": 34,
  "p": 35,
  "\r": 36,
  "l": 37,
  "j": 38,
  "k": 40,
  ",": 43,
  "n": 45,
  "m": 46,
  ".": 47,
  " ": 49,
  "\u{7F}": 51,
]

func press(_ key: Character,
           _ held: [String] = [])
{
  let held = held + (key.isUppercase ? ["shift"] : [])
  if !held.isEmpty { hand("hold", ["keys": held]) }
  hand("key", [
    "characters": String(key),
    "code": codes[Character(key.lowercased())] ?? 0,
  ])
  if !held.isEmpty { hand("hold", ["keys": [String]()]) }
}

func type(_ text: String)
{
  for key in text
  {
    press(key)
  }
}

// MARK: places

struct Place
{
  var text = ""
  var value = ""
  var x = 0.0
  var y = 0.0
  var width = 0.0
  var height = 0.0

  var middle: Double
  {
    x + width / 2
  }
}

/// Every line of text on show, from the top left of the window.
func labels() -> [Place]
{
  let places = call("ui.where") as? [String: Any]
  let start = places?["content"] as? [Double] ?? [0, 0]
  return (places?["labels"] as? [[String: Any]] ?? []).compactMap
  { label in
    guard let text = label["text"] as? String, let frame = label["frame"] as? [Double] else { return nil }

    return Place(text: text,
                 x: frame[0] - start[0],
                 y: frame[1] - start[1] + frame[3] / 2,
                 width: frame[2],
                 height: frame[3])
  }
}

func areas() -> [(kind: String, frame: [Double])]
{
  var out: [(kind: String, frame: [Double])] = []
  for area in call("ui.areas") as? [[String: Any]] ?? []
  {
    let kind = area["kind"] as? String ?? ""
    let frame = area["frame"] as? [Double] ?? [0, 0, 0, 0]
    out.append((kind, frame))
  }
  return out
}

/// The controls of the Retarget panel, which start at its From menu.
func controls() -> [Place]
{
  let all = (call("ui.properties") as? [[String: Any]] ?? []).map
  {
    Place(text: $0["name"] as? String ?? "",
          value: $0["value"] as? String ?? "",
          x: $0["x"] as? Double ?? 0,
          y: $0["y"] as? Double ?? 0,
          width: $0["width"] as? Double ?? 0)
  }
  guard let first = all.firstIndex(where: { $0.text == "From" }) else { return [] }

  return Array(all[first...])
}

func control(_ name: String) -> Place?
{
  controls().first { $0.text == name }
}

func number(_ value: String) -> Double
{
  Double(value) ?? .nan
}

/// The area that holds a point across, from its top to its bottom where a control can be pressed.
func panel(at x: Double) -> (middle: Double, top: Double, bottom: Double)
{
  var frame: [Double] = [0, 0, 400, 0]
  for area in areas() where x >= area.frame[0]
    && x <= area.frame[0] + area.frame[2]
    && area.frame[3] > frame[3]
  {
    frame = area.frame
  }
  return (frame[0] + frame[2] / 2, frame[1] + 70, frame[1] + frame[3] - 30)
}

/// Turns the wheel over the panel until a control of it can be pressed.
func reach(_ find: () -> Place?) -> Place?
{
  for _ in 0 ..< 60
  {
    guard let place = find() else { return nil }

    let panel = panel(at: place.x)
    if place.y > panel.top, place.y < panel.bottom { return place }

    let middle = (panel.top + panel.bottom) / 2
    let turn = max(min(middle - place.y, 1200), -1200)
    hand("scroll", [
      "to": [
        panel.middle,
        middle,
      ],
      "seconds": 0.05,
      "points": turn,
    ])
    wait(0.08)
  }
  return nil
}

/// Turns the wheel over the properties, with more points to go up and fewer to go down.
func wheel(_ points: Double)
{
  let side = areas().first { $0.kind == "Properties" }?.frame ?? [0, 0, 400, 800]
  hand("scroll", [
    "to": [
      side[0] + side[2] / 2,
      side[1] + side[3] / 2,
    ],
    "seconds": 0.05,
    "points": points,
  ])
  wait(0.08)
}

/// Looks down the properties for a line of text that can be pressed, from where they are and then from their top.
func seek(_ words: String,
          _ fits: (Place) -> Bool) -> Place?
{
  for turn in 0 ..< 60
  {
    if turn == 1 { wheel(20000) }
    let found = labels().first
    { label in
      guard label.text == words, fits(label) else { return false }

      let panel = panel(at: label.x)
      return label.y > panel.top && label.y < panel.bottom
    }
    if let found { return found }
    if turn > 0 { wheel(-300) }
  }
  return nil
}

/// The left edge of the properties, where the panels have their titles.
func isTitle(_ label: Place) -> Bool
{
  let side = areas().first { $0.kind == "Properties" }?.frame ?? [0, 0, 400, 800]
  return label.x > side[0] && label.x < side[0] + 90
}

/// An option of an open menu, which is a line of text under it in its column.
func choice(_ words: String,
            under menu: Place) -> Place?
{
  labels().first
  { label in
    guard label.text == words, label.x > menu.x - 12, label.x < menu.x + menu.width else { return false }

    return label.y > menu.y + 12 && label.y < panel(at: label.x).bottom
  }
}

/// Reads a control until it stays where it is, since the panel moves as menus open and close.
func settled(_ name: String) -> Place?
{
  var last = control(name)
  for _ in 0 ..< 20
  {
    wait(0.12)
    let now = control(name)
    if let now, let last, abs(now.y - last.y) < 0.5 { return now }
    last = now
  }
  return last
}

// MARK: panel

@discardableResult
func pick(_ name: String,
          _ option: String,
          matching: ((String) -> Bool)? = nil) -> Bool
{
  guard reach({ settled(name) }) != nil, var menu = settled(name)
  else
  {
    check(false, "\(name) menu is in the panel")
    stop()
  }

  if menu.value == option { return true }

  // the menu opens downward, so it is brought near the top first
  let top = panel(at: menu.x).top
  if menu.y > top + 60
  {
    wheel(top + 40 - menu.y)
    menu = settled(name) ?? menu
  }
  click(menu.middle, menu.y)
  wait(0.3)

  // a long menu has a search box where a short one has its first option
  let first = labels().filter { $0.x > menu.x - 12 && $0.x < menu.x + menu.width && $0.y > menu.y + 12 }.map(\.y).min() ?? 0
  if first > menu.y + 35
  {
    click(menu.middle, menu.y + 25)
    type(option)
    wait(0.3)
  }

  var wanted = option
  if let matching, let found = labels().first(where: { $0.x > menu.x - 12 && $0.y > menu.y + 12 && matching($0.text) })
  {
    wanted = found.text
  }
  guard until(3, { choice(wanted, under: menu) != nil }), let row = choice(wanted, under: menu)
  else
  {
    check(false, "\(name) menu lists \(wanted)")
    stop()
  }

  click(row.x + 12, row.y)
  _ = until(3) { control(name)?.value == wanted }
  let now = control(name)?.value ?? ""
  guard check(now == wanted, "\(name) menu picks \(wanted), reads \(now)") else { stop() }
  return true
}

@discardableResult
func enter(_ name: String,
           _ value: Double) -> Bool
{
  guard let field = reach({ control(name) }) else { return check(false, "\(name) field is in the panel") }

  click(field.middle, field.y)
  type(String(format: "%.3f", value))
  press("\r")
  wait(0.1)
  let now = number(control(name)?.value ?? "")
  return check(abs(now - value) < 0.0006, "\(name) takes \(value) typed, reads \(now)")
}

@discardableResult
func write(_ name: String,
           _ words: String) -> Bool
{
  guard let field = reach({ control(name) }) else { return check(false, "\(name) field is in the panel") }
  if field.value == words { return true }

  click(field.middle, field.y)
  press("a", ["command"])
  if words.isEmpty { press("\u{7F}") } else { type(words) }
  press("\r")
  wait(0.1)
  let now = control(name)?.value ?? "missing"
  return check(now == words, "\(name) takes \"\(words)\" typed, reads \"\(now)\"")
}

/// The range and step of each slider the fits use.
let ranges: [String: (range: ClosedRange<Double>, step: Double)] = [
  "Speed": (0.25 ... 4, 0.05),
  "Bob": (0 ... 2, 0.05),
  "Step Length": (0.25 ... 2, 0.01),
  "Lean": (-45 ... 45, 1),
  "Left Arm Swing": (0 ... 1, 0.05),
  "Right Arm Swing": (0 ... 1, 0.05),
  "Weapon Droop": (-80 ... 80, 1),
  "Heading": (-180 ... 180, 1),
  "Balance": (0 ... 5, 0.1),
]

@discardableResult
func slide(_ name: String,
           _ value: Double) -> Bool
{
  guard let slot = ranges[name], let slider = reach({ control(name) })
  else { return check(false, "\(name) slider is in the panel") }
  if abs(number(slider.value) - value) < slot.step / 2 { return true }

  let part = (value - slot.range.lowerBound) / (slot.range.upperBound - slot.range.lowerBound)
  hand("down", [
    "to": [slider.middle, slider.y],
    "seconds": 0.12,
  ])
  hand("up", [
    "to": [
      slider.x + slider.width * part,
      slider.y,
    ],
    "seconds": 0.25,
    "bend": 0.0,
  ])
  wait(0.08)

  // a step is less than a point wide on some of them, so its arrow takes the last one the way a person would
  for _ in 0 ..< 6
  {
    let now = number(control(name)?.value ?? "")
    guard abs(now - value) > slot.step / 2 else { break }

    click(now > value ? slider.x + 5 : slider.x + slider.width - 5, slider.y)
  }
  let now = number(control(name)?.value ?? "")
  return check(abs(now - value) < slot.step / 2, "\(name) drags to \(value), reads \(now)")
}

@discardableResult
func turn(_ name: String,
          _ on: Bool) -> Bool
{
  guard let box = reach({ control(name) }) else { return check(false, "\(name) checkbox is in the panel") }
  if box.value == "\(on)" { return true }

  click(box.x + 8, box.y)
  let now = control(name)?.value ?? ""
  return check(now == "\(on)", "\(name) clicks \(on ? "on" : "off"), reads \(now)")
}

func clip(_ name: String) -> [String: Any]?
{
  let clips = (call("animation", ["path": hero]) as? [String: Any])?["clips"] as? [[String: Any]]
  return clips?.first { $0["name"] as? String == name }
}

func seconds(_ name: String) -> Double
{
  clip(name)?["seconds"] as? Double ?? -1
}

/// Presses the Retarget button under the panel's last checkbox and waits for the fit to land.
@discardableResult
func retarget(_ made: [String]) -> Bool
{
  let before = (call("history") as? [String: Any])?["done"] as? [String] ?? []
  let button = reach
  {
    guard let last = control("Close Loop") else { return nil }

    return labels().first { $0.text == "Retarget" && $0.y > last.y }
  }
  guard let button
  else
  {
    check(false, "the Retarget button is in the panel")
    stop()
  }

  let start = Date()
  click(button.middle, button.y)
  let landed = until(90)
  {
    let history = (call("history") as? [String: Any])?["done"] as? [String] ?? []
    return history.count > before.count && !labels().contains { $0.text == "Retargeting…" }
  }
  guard check(landed, "Retarget makes \(made.joined(separator: ", ")) in \(String(format: "%.1f", Date().timeIntervalSince(start))) s") else { stop() }
  for name in made
  {
    check(seconds(name) > 0.2, String(format: "\(name) is %.3f s long", seconds(name)))
  }
  return landed
}

func viewport() -> [Double]
{
  let frame = areas().max { $0.frame[2] * $0.frame[3] < $1.frame[2] * $1.frame[3] }?.frame ?? [0, 0, 800, 600]
  return [
    frame[0] + frame[2] / 2,
    frame[1] + frame[3] / 2,
  ]
}

// MARK: fits

struct Fit
{
  var name: String
  var source: String
  var clip: String
  var span: ClosedRange<Double>?
  var step = 1.0
  var bob = 1.0
  var lean = 0.0
  var heading = 0.0
  var left = 0.75
  var right = 0.5
  var droop = 0.0
  /// Whether the arms keep the pose they hold for every weapon, the way they do behind a guard.
  var guards = false
  var steadies = true

  init(_ name: String,
       _ source: String,
       clip: String? = nil,
       _ span: ClosedRange<Double>? = nil,
       change: (inout Fit) -> Void = { _ in })
  {
    self.name = name
    self.source = source
    self.clip = clip ?? source
    self.span = span
    change(&self)
  }
}

func walk(_ way: String) -> Fit
{
  switch way
  {
    case "Back": Fit("walkBack", "Neutral_BW", 101.5 ... 102.667) { $0.step = 1.4 }
    case "Left": Fit("walkLeft", "Neutral_SW", 10.133 ... 11.3)
  {
    $0.step = 1.12
    $0.heading = 10
  }
    case "Right": Fit("walkRight", "Neutral_SW", 28.967 ... 30.133)
  {
    $0.step = 1.12
    $0.heading = -11
  }
    default: Fit("walk", "Neutral_FW", 9.6 ... 10.933) { $0.step = 1.08 }
  }
}

func run(_ way: String,
         _ heading: Double) -> Fit
{
  Fit("run" + way, "16_46", 0.433 ... 1.1)
  {
    $0.step = 1.08
    $0.heading = heading
    $0.left = 0.3
    $0.right = 0.25
    $0.droop = 22
  }
}

var fits = [
  Fit("idle", "l1", clip: "Idle_Loop")
  {
    $0.droop = 30
    $0.steadies = false
  },
]
for way in [
  "",
  "Back",
  "Left",
  "Right",
]
{
  fits.append(walk(way))
  var covered = walk(way)
  covered.name = "guardWalk" + way
  covered.guards = true
  fits.append(covered)
}

fits += [
  run("", 0),
  run("Left", 90),
  run("Right", -90),
  Fit("runBack", "Neutral_BR", 8.733 ... 9.4)
  {
    $0.step = 1.35
    $0.heading = 21
    $0.left = 0.3
    $0.right = 0.25
    $0.droop = 22
  },
  Fit("sprint", "l1", clip: "Sprint_Loop")
  {
    $0.step = 0.76
    $0.bob = 0.6
    $0.lean = -14
    $0.left = 0.3
    $0.right = 0.25
    $0.droop = 22
    $0.steadies = false
  },
]
if !only.isEmpty { fits.removeAll { !only.contains($0.name) } }

func set(_ fit: Fit)
{
  let stem = fit.source
  pick("From", stem) { $0 == stem || $0.trimmingCharacters(in: CharacterSet(charactersIn: "_")) == stem }
  pick("Clip", fit.clip) { $0 == fit.clip || $0.trimmingCharacters(in: CharacterSet(charactersIn: "_")) == fit.clip }
  if let span = fit.span
  {
    enter("End", span.upperBound)
    enter("Start", span.lowerBound)
  }
  write("Name", fit.name)
  pick("Hold", fit.guards ? "guard" : "idle")
  slide("Bob", fit.bob)
  slide("Step Length", fit.step)
  slide("Lean", fit.lean)
  slide("Left Arm Swing", fit.left)
  slide("Right Arm Swing", fit.right)
  slide("Weapon Droop", fit.droop)
  slide("Heading", fit.heading)
  slide("Balance", 0)
  turn("Held Wrists", fit.name != "idle")
  turn("Travel", false)
  turn("Face Ahead", fit.steadies)
  turn("Close Loop", fit.steadies)
}

/// Makes a clip for everything she can carry. Two hands on one weapon are held still, so those come first, and the
/// clip without an ending is made over again with the arms the others have.
func make(_ fit: Fit)
{
  note("\n\(fit.name)")
  set(fit)
  if fit.name == "idle"
  {
    pick("Held Arms", "None")
    turn("Both Hands on the Grip", false)
    write("Endings", "Blade")
    retarget([
      "idle",
      "idleBlade",
    ])
    return
  }

  let droop = fit.droop
  slide("Weapon Droop", 0)
  pick("Held Arms", "Both")
  turn("Both Hands on the Grip", true)
  write("Endings", "Two, Wall")
  retarget([
    fit.name + "Two",
    fit.name + "Wall",
  ])
  turn("Both Hands on the Grip", false)
  if !fit.guards { pick("Held Arms", "None") }
  slide("Weapon Droop", droop)
  write("Endings", "Blade, Shield, Bare")
  retarget([
    fit.name,
    fit.name + "Blade",
    fit.name + "Shield",
    fit.name + "Bare",
  ])
}

// MARK: scene

try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
try? FileManager.default.removeItem(at: scene)
do { try FileManager.default.copyItem(at: character, to: scene) }
catch { fatalError("can't copy the character, \(error)") }
/// its materials read their pictures from beside it
let pictures = folder.appendingPathComponent("textures")
try? FileManager.default.createSymbolicLink(at: pictures,
                                            withDestinationURL: character.deletingLastPathComponent()
                                              .appendingPathComponent("textures"))
guard FileManager.default.fileExists(atPath: pictures.path) else { fatalError("the character's textures are missing") }

let started = Date()
call("open", ["path": scene.path])
call("shading", ["mode": "material"])
call("camera", [
  "focus": [0, 0.85, 0],
  "distance": 4,
  "pitch": -8,
  "yaw": 40,
])
hand("show")
wait(1)

if let tab = labels().first(where: { $0.text == "Animation" }) { click(tab.middle, tab.y) }
else { call("tab", ["tab": "Animation"]) }
check(until(10) { labels().contains { $0.text == "Retarget" } || !controls().isEmpty || labels().contains { $0.text == "Clips" } },
      "the Animation tab opens")
call("select", ["paths": [hero]])
wait(0.5)

// MARK: drops

note("\ndrops")
let files = Set(fits.map(\.source)).sorted().map { $0 == "l1" ? library : captured + "/" + $0 + ".bvh" }
for file in files
{
  let name = URL(fileURLWithPath: file).lastPathComponent
  let before = (call("history") as? [String: Any])?["done"] as? [String] ?? []
  let took = call("ui.drop", [
    "file": file,
    "at": viewport(),
  ]) as? [String: Any]
  let caption = took?["caption"] as? String ?? ""
  guard check(took?["taken"] as? Bool == true, "the viewport takes \(name), saying \"\(caption)\"") else { stop() }
  let landed = until(30)
  {
    ((call("history") as? [String: Any])?["done"] as? [String] ?? []).count > before.count
  }
  guard check(landed, "\(name) imports as one undo step") else { stop() }
  wait(0.5)
}

/// a file no importer reads has to be turned away
let odd = folder.appendingPathComponent("notes.txt")
try? "nothing".write(to: odd,
                     atomically: true,
                     encoding: .utf8)
let refused = call("ui.drop", [
  "file": odd.path,
  "at": viewport(),
]) as? [String: Any]
check(refused?["taken"] as? Bool == false, "the viewport turns away a .txt")

// MARK: fits by hand

guard let row = seek(String(hero.dropFirst()), isTitle)
else
{
  check(false, "the Characters list has \(hero.dropFirst())")
  stop()
}

click(row.x + 10, row.y)
wait(0.8)

// the grid of clips scrolls by itself, so it is folded away to reach what is under it
if let title = seek("Clips", isTitle) { click(title.x + 10, title.y) }
wait(0.3)
if controls().isEmpty, let title = seek("Retarget", isTitle) { click(title.x + 10, title.y) }
guard check(until(5) { !controls().isEmpty }, "the Retarget panel opens") else { stop() }

for (index, fit) in fits.enumerated()
{
  let was = seconds(fit.name)
  make(fit)
  guard index == min(1, fits.count - 1) else { continue }

  // the last fit goes away with one undo and comes back with one redo
  let made = seconds(fit.name)
  let count = { ((call("history") as? [String: Any])?["done"] as? [String] ?? []).count }
  let done = count()
  hand("move", [
    "to": viewport(),
    "seconds": 0.3,
  ])
  press("z", ["command"])
  check(until(10) { count() == done - 1 }, "one undo takes \(fit.name) back")
  press("z", [
    "command",
    "shift",
  ])
  check(until(10) { count() == done && abs(seconds(fit.name) - made) < 0.01 },
        String(format: "one redo brings \(fit.name) back, %.3f s before and %.3f s after", was, made))
}

// MARK: play and save

note("\nplayback")
for fit in fits
{
  call("animation.play", [
    "path": hero,
    "clip": fit.name,
  ])
  wait(1.5)
  let stats = call("stats") as? [String: Any]
  let fps = stats?["fps"] as? Double ?? 0
  check(fps > 0, String(format: "\(fit.name) plays at %.0f fps", fps))
}

hand("move", [
  "to": viewport(),
  "seconds": 0.3,
])
let saved = { (try? FileManager.default.attributesOfItem(atPath: scene.path))?[.modificationDate] as? Date ?? .distantPast }
let old = saved()
press("s", ["command"])
if !check(until(30) { saved() > old }, "command S saves the scene") { call("save") }

hand("hide")
note("\n\(failures == 0 ? "everything passed" : "\(failures) failed"), \(Int(Date().timeIntervalSince(started))) s")
