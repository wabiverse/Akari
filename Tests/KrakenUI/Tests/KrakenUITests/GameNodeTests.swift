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

/// Plays graphs of game nodes and measures what they do to the scene.
@Suite(.serialized)
struct GameNodeTests
{
  private let crate = "/World/Crate"
  private let pillar = "/World/Pillar"
  private let ball = "/World/Ball"
  private let hero = "/World/Hero"

  private func work(_ body: (KrakenApp) throws -> Void) throws
  {
    let app = try KrakenApp(scene: "GameNodes")
    defer { app.quit() }

    try body(app)
  }

  private func entity(_ app: KrakenApp,
                      _ path: String,
                      _ part: String) throws -> SIMD3<Double>
  {
    let numbers = try app.info("game.entity", ["path": path])[part] as? [NSNumber] ?? []
    guard numbers.count == 3 else { throw Failure("the game gives no \(part) for \(path)") }

    return SIMD3(numbers[0].doubleValue, numbers[1].doubleValue, numbers[2].doubleValue)
  }

  /// how far something is turned around one axis, from 0 up to 360 degrees, when it only turns around that one
  private func angle(_ app: KrakenApp,
                     _ path: String,
                     around axis: Int) throws -> Double
  {
    let turn = try entity(app, path, "rotation")

    // angles past 90 degrees around y read back as half turns around x and z
    let around = axis == 1 && abs(turn.x) > 90 ? 180 - turn.y : turn[axis]
    return around < 0 ? around + 360 : around
  }

  /// how fast a number grows each second, reading it often enough that a full turn is never missed
  private func rate(_ app: KrakenApp,
                    over seconds: Double = 2,
                    wrapping: Double? = nil,
                    _ read: () throws -> Double) throws -> Double
  {
    var last = try read()
    var total = 0.0
    let start = Date()
    while Date().timeIntervalSince(start) < seconds
    {
      app.pause(0.05)
      let now = try read()
      var change = now - last
      if let wrapping
      {
        if change < -wrapping / 2 { change += wrapping }
        if change > wrapping / 2 { change -= wrapping }
      }
      total += change
      last = now
    }
    return total / Date().timeIntervalSince(start)
  }

  private func isNear(_ value: Double,
                      _ wanted: Double,
                      within share: Double = 0.15) -> Bool
  {
    abs(value - wanted) <= abs(wanted) * share
  }

  private func caption(_ app: KrakenApp) throws -> String
  {
    try app.info("game.hud")["caption"] as? String ?? ""
  }

  /// the numbers that the bars on the screen show, by their labels
  private func bars(_ app: KrakenApp) throws -> [String: Double]
  {
    let meters = try app.info("game.hud")["meters"] as? [[String: Any]] ?? []
    return Dictionary(uniqueKeysWithValues: meters.map { ($0["label"] as? String ?? "", ($0["value"] as? NSNumber)?.doubleValue ?? -1) })
  }

  private func warnings(_ app: KrakenApp) throws -> [String]
  {
    let log = try app.call("log", ["level": "warning"]) as? [[String: Any]] ?? []
    return log.compactMap { $0["text"] as? String }
  }

  // MARK: moving and turning

  @Test(arguments: [0, 1, 2])
  func onStartSpinsAroundAnyAxis(_ axis: Int) throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      let turn = try app.flow(graph, [
        "On Start",
        "Turn By",
      ])[1]
      var speed = [0.0, 0, 0]
      speed[axis] = 90
      try app.set(graph,
                  turn,
                  "speed",
                  speed)

      try app.call("game.play")
      let place = try entity(app, crate, "position")
      let spin = try rate(app,
                          over: 5,
                          wrapping: 360) { try angle(app, crate, around: axis) }
      #expect(isNear(spin, 90), "it turns \(spin) degrees a second and was told 90")
      #expect(try entity(app, crate, "position") == place, "and stays where it is")
    }
  }

  @Test
  func anUntouchedTurnSpinsAroundUp() throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      _ = try app.flow(graph, [
        "On Start",
        "Turn By",
        "Flash Screen",
      ])

      try app.call("game.play")
      let spin = try rate(app,
                          over: 5,
                          wrapping: 360) { try angle(app, crate, around: 1) }
      #expect(isNear(spin, 90), "it turns \(spin) degrees a second around y")
    }
  }

  @Test(arguments: [
    "On Start",
    "Every Frame",
  ])
  func movingAndTurningGoTogether(_ event: String) throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      let nodes = try app.flow(graph, [
        event,
        "Move By",
        "Turn By",
      ])
      try app.set(graph,
                  nodes[1],
                  "speed",
                  [0, 0.5, 0])

      try app.call("game.play")

      // the first frames of a game are uneven, and a slow machine needs longer for a steady rate
      app.pause(1)
      let climb = try rate(app, over: 5) { try entity(app, crate, "position").y }
      let spin = try rate(app,
                          over: 5,
                          wrapping: 360) { try angle(app, crate, around: 1) }
      #expect(isNear(climb, 0.5), "it climbs \(climb) a second and was told 0.5")
      #expect(isNear(spin, 90), "it turns \(spin) degrees a second and was told 90")
    }
  }

  @Test
  func aKeyStartsAndStopsASpin() throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      let start = try app.flow(graph, [
        "Key Pressed",
        "Turn By",
      ])
      try app.set(graph,
                  start[0],
                  "key",
                  "E")
      let stop = try app.flow(graph, [
        "Key Pressed",
        "Turn By",
      ])
      try app.set(graph,
                  stop[0],
                  "key",
                  "Q")
      try app.set(graph,
                  stop[1],
                  "speed",
                  [0, 0, 0])

      func tap(_ key: String) throws
      {
        for pressed in [
          true,
          false,
        ]
        {
          try app.call("game.input", [
            "key": key,
            "pressed": pressed,
          ])
          app.pause(0.2)
        }
      }

      func spin() throws -> Double
      {
        try rate(app, wrapping: 360) { try angle(app, crate, around: 1) }
      }

      try app.call("game.play")
      #expect(try abs(spin()) < 0.1, "nothing turns before a key goes down")
      try tap("E")
      #expect(try isNear(spin(), 90), "one tap sets it turning")
      try tap("Q")
      #expect(try abs(spin()) < 0.1, "and the other one stops it")
    }
  }

  @Test
  func walkingStopsAtThePlace() throws
  {
    try work
    { app in
      for path in [
        crate,
        hero,
      ]
      {
        let graph = try app.logic(on: path)
        let walk = try app.flow(graph, [
          "On Start",
          "Walk Toward",
        ])[1]
        try app.set(graph,
                    walk,
                    "place",
                    [3, 0, 3])
        try app.set(graph,
                    walk,
                    "speed",
                    1.5)
      }

      try app.call("game.play")
      for path in [
        crate,
        hero,
      ]
      {
        func away() throws -> Double
        {
          let place = try entity(app, path, "position")
          return ((place.x - 3) * (place.x - 3) + (place.z - 3) * (place.z - 3)).squareRoot()
        }

        #expect(try app.until(6) { try away() < 0.25 }, "\(path) gets there")
        app.pause(1)
        #expect(try away() < 0.25, "and stays there")
      }
    }
  }

  // MARK: other things in the scene

  @Test
  func aGraphMovesSomethingElse() throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      let other = try app.flow(graph, [
        "On Start",
        "Turn By",
      ])[1]
      let find = try app.node(graph, "Something Else")
      try app.set(graph,
                  find,
                  "path",
                  pillar)
      try app.wire(graph, (find, "entity"), (other, "entity"))

      let mine = try app.flow(graph, [
        "On Start",
        "Turn By",
      ])[1]
      let this = try app.node(graph, "This One")
      try app.wire(graph, (this, "entity"), (mine, "entity"))

      try app.call("game.play")
      for path in [
        pillar,
        crate,
      ]
      {
        let spin = try rate(app, wrapping: 360) { try angle(app, path, around: 1) }
        #expect(isNear(spin, 90), "\(path) turns \(spin) degrees a second and was told 90")
      }
    }
  }

  @Test(arguments: [
    true,
    false,
  ])
  func thingsWithNoPhysicsTouch(_ picksOne: Bool) throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      let move = try app.flow(graph, [
        "On Start",
        "Move By",
      ])[1]
      try app.set(graph,
                  move,
                  "speed",
                  [1, 0, 0])
      let touch = try app.flow(graph, [
        "On Touch",
        "Show Text",
      ])
      try app.set(graph,
                  touch[1],
                  "text",
                  "bump")

      if picksOne
      {
        try app.set(graph,
                    touch[0],
                    "other",
                    pillar)
      }
      else
      {
        // the pillar has to be in the game to be touched, which a graph of its own does
        let other = try app.logic(on: pillar)
        _ = try app.flow(other, [
          "Every Frame",
          "Move By",
        ])
      }

      try app.call("game.play")
      #expect(try caption(app).isEmpty, "nothing touches at first")
      #expect(try app.until(6) { try caption(app) == "bump" }, "the crate touches the pillar")
      let gap = try 4 - entity(app, crate, "position").x
      #expect(gap > 0.5 && gap < 1.1, "right when their sides meet, with their middles \(gap) apart")
    }
  }

  @Test
  func pushingNeedsABody() throws
  {
    try work
    { app in
      for path in [
        ball,
        crate,
      ]
      {
        let graph = try app.logic(on: path)
        _ = try app.flow(graph, [
          "On Start",
          "Push",
        ])
      }

      try app.call("game.play")
      #expect(try app.until { try entity(app, ball, "position").y > 0.8 }, "the ball flies up")
      #expect(try app.until { try warnings(app).contains { $0.contains("Crate") && $0.contains("rigid body") } },
              "and the user learns why the crate doesn't")
    }
  }

  // MARK: what decides

  @Test
  func theFlowGoesWhereItShould() throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)

      /// counts under a name whenever the flow gets here
      func count(_ name: String,
                 by amount: Double = 1,
                 after node: String,
                 _ output: String = "then") throws
      {
        let add = try app.node(graph, "Add to Value")
        try app.set(graph,
                    add,
                    "name",
                    name)
        try app.set(graph,
                    add,
                    "value",
                    amount)
        try app.wire(graph, (node, output), (add, "run"))

        let shown = try app.flow(graph, [
          "Every Frame",
          "Show Bar",
        ])[1]
        let value = try app.node(graph, "Get Value")
        try app.set(graph,
                    value,
                    "name",
                    name)
        try app.set(graph,
                    shown,
                    "label",
                    name)
        try app.wire(graph, (value, "number"), (shown, "value"))
      }

      try count("once", after: app.flow(graph, [
        "Every Frame",
        "Only Once",
      ])[1])

      let cooldown = try app.flow(graph, [
        "Every Frame",
        "Cooldown",
      ])[1]
      try app.set(graph,
                  cooldown,
                  "seconds",
                  60)
      try count("cooldown", after: cooldown)

      let loop = try app.flow(graph, [
        "On Start",
        "Repeat",
      ])[1]
      try app.set(graph,
                  loop,
                  "count",
                  5)
      try count("repeat", after: loop, "each")

      let sequence = try app.flow(graph, [
        "On Start",
        "Sequence",
      ])[1]
      try count("sequence", after: sequence, "first")
      try count("sequence",
                by: 10,
                after: sequence,
                "second")
      try count("sequence",
                by: 100,
                after: sequence,
                "third")

      let branch = try app.flow(graph, [
        "On Start",
        "Branch",
      ])[1]
      try count("yes", after: branch, "yes")
      try count("no", after: branch, "no")

      let wait = try app.flow(graph, [
        "On Start",
        "Wait",
      ])[1]
      try app.set(graph,
                  wait,
                  "seconds",
                  2)
      try count("wait", after: wait)

      let every = try app.node(graph, "Every So Often")
      try app.set(graph,
                  every,
                  "seconds",
                  0.5)
      try count("every", after: every)

      try app.call("game.play")
      #expect(try app.until { try bars(app)["repeat"] == 5 }, "a repeat runs all its times")
      #expect(try bars(app)["wait"] == 0, "a wait holds the flow")
      #expect(try app.until { try bars(app)["wait"] == 1 }, "and lets it go on later")

      app.pause(1)
      let counts = try bars(app)
      #expect(counts["once"] == 1)
      #expect(counts["cooldown"] == 1)
      #expect(counts["sequence"] == 111)
      #expect(counts["yes"] == 0)
      #expect(counts["no"] == 1)
      #expect(counts["wait"] == 1)
      #expect((counts["every"] ?? 0) >= 4, "every half second for three seconds")
    }
  }

  @Test
  func spawningAsksForAModel() throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      let spawn = try app.flow(graph, [
        "On Start",
        "Spawn",
      ])[1]

      // without a model the node says what it needs, and the game says so too and plays on
      try app.call("game.play")
      #expect(try app.until { try (app.graph(graph)["faults"] as? [String: String])?[spawn] == "pick a model for it" })
      func warnings() throws -> [String]
      {
        try (app.call("log", ["level": "warning"]) as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }
      }
      #expect(try app.until { try warnings().contains("Nothing was spawned: no model was picked") }, "the game says why")
      #expect(try app.call("game.state") as? String == "playing", "and it plays on")
      try app.call("game.stop")

      // a name that is wrong doesn't end the game either
      try app.set(graph,
                  spawn,
                  "model",
                  "Crat")
      try app.call("game.play")
      #expect(try app.until { try warnings().contains("Nothing was spawned: no model named Crat in the asset library") })
      #expect(try app.call("game.state") as? String == "playing")
      try app.call("game.stop")

      try app.set(graph,
                  spawn,
                  "model",
                  "Crate")
      try app.call("game.play")
      let isThere = try app.until(20)
      {
        try (app.call("prims") as? [[String: Any]] ?? []).contains { ($0["path"] as? String)?.hasSuffix("/Crate") == true }
      }
      #expect(isThere, "a crate from the library is in the game")
    }
  }

  // MARK: every node there is

  @Test
  func everyNodeRuns() throws
  {
    try work
    { app in
      let graph = try app.logic(on: crate)
      let designs = try app.call("nodes.designs", ["purpose": "game"]) as? [[String: String]] ?? []
      #expect(designs.count > 40, "the menu has \(designs.count) nodes")

      var plugs: [String: (inputs: [String], outputs: [String])] = [:]
      var made: [(path: String, title: String)] = []
      for design in designs where design["id"] != "game.end"
      {
        let title = design["title"] ?? ""
        try made.append((app.node(graph, title), title))
      }
      for node in try app.graph(graph)["nodes"] as? [[String: Any]] ?? []
      {
        let inputs = (node["inputs"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        plugs[node["path"] as? String ?? ""] = (inputs, node["outputs"] as? [String] ?? [])
      }

      let frame = try app.node(graph, "Every Frame")
      let begin = try app.node(graph, "On Start")
      for (path, title) in made
      {
        guard let plug = plugs[path] else { throw Failure("the graph lost \(title)") }

        if plug.inputs.contains("run")
        {
          // both ways a flow can get to it, which some nodes are written differently for
          try app.wire(graph, (frame, "then"), (path, "run"))
          let twin = try app.node(graph, title)
          try app.wire(graph, (begin, "then"), (twin, "run"))
        }
        else if plug.outputs.contains("then")
        {
          let next = try app.node(graph, "Add to Value")
          try app.wire(graph, (path, "then"), (next, "run"))
        }
        else
        {
          for output in plug.outputs where output != "entity"
          {
            let next = try app.flow(graph, [
              "Every Frame",
              "Set Value",
            ])[1]
            try app.wire(graph, (path, output), (next, "value"))
          }
        }
      }

      try app.call("game.play")
      app.pause(2)
      #expect(try app.call("game.state") as? String == "playing", "a graph with every node compiles and keeps playing")
      let errors = try app.call("log", ["level": "error"]) as? [[String: Any]] ?? []
      #expect(errors.isEmpty, "\(errors.compactMap { $0["text"] as? String })")
    }
  }
}
