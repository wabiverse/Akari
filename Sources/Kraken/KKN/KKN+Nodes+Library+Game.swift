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

extension Kraken.Nodes
{
  /// How a node of a game graph reads in Swift.
  ///
  /// `$name` stands for what is plugged into a socket, `@name` for whatever follows a flow output, and `#` for a number
  /// that no other node has. `{name:a=x|b=y|*=z}` picks by what a choice is set to.
  enum Phrase
  {
    enum Moment
    {
      case start
      case frame
    }

    /// The node's only value.
    case value(String)
    /// A value for each output.
    case values([String: String])
    /// The node's only value, by what its choice is set to.
    case choice(String, [String: String])
    /// Something that happens when the flow gets here.
    case step(String)
    /// a step that moves something at a speed, written one way for every frame and another for setting it going once
    case motion(frame: String, once: String)
    /// Where a flow begins.
    case event(Moment, String)
    /// A step that remembers something between frames, with what it declares first.
    case remembering([String], String)
    /// An event that remembers something between frames.
    case watching([String], String)
  }
}

private extension Kraken.Nodes.Design
{
  /// A node that does one thing and carries on.
  static func action(_ id: String,
                     _ title: String,
                     _ category: Category,
                     _ summary: String,
                     _ inputs: [Kraken.Nodes.Socket],
                     _ code: String) -> Self
  {
    Self(id: "game.\(id)",
         title: title,
         category: category,
         summary: summary,
         inputs: [.flow("run", "Run")] + inputs,
         outputs: [.flow("then", "Then")],
         phrase: .step(code + "\n@then"))
  }

  /// makes a node that moves something at a speed for as long as the flow runs, or from then on when it runs once
  static func motion(_ id: String,
                     _ title: String,
                     _ summary: String,
                     _ inputs: [Kraken.Nodes.Socket],
                     frame: String,
                     once: String) -> Self
  {
    var design = action(id,
                        title,
                        .actions,
                        summary,
                        [.entity()] + inputs,
                        frame)
    design.phrase = .motion(frame: frame + "\n@then", once: once + "\n@then")
    return design
  }

  /// the same node, marked as one that lets the flow through at single moments
  var momentary: Self
  {
    var design = self
    design.isMoment = true
    return design
  }

  static func value(_ id: String,
                    _ title: String,
                    _ category: Category,
                    _ summary: String,
                    _ inputs: [Kraken.Nodes.Socket],
                    _ output: Kraken.Nodes.Socket,
                    _ code: String) -> Self
  {
    Self(id: "game.\(id)",
         title: title,
         category: category,
         summary: summary,
         inputs: inputs,
         outputs: [output],
         phrase: .value(code))
  }

  /// A value that needs nothing to work out.
  static func value(_ id: String,
                    _ title: String,
                    _ category: Category,
                    _ summary: String,
                    _ output: Kraken.Nodes.Socket,
                    _ code: String) -> Self
  {
    value(id,
          title,
          category,
          summary,
          [],
          output,
          code)
  }

  static func event(_ id: String,
                    _ title: String,
                    _ summary: String,
                    _ phrase: Kraken.Nodes.Phrase) -> Self
  {
    event(id,
          title,
          summary,
          [],
          phrase)
  }

  static func event(_ id: String,
                    _ title: String,
                    _ summary: String,
                    _ inputs: [Kraken.Nodes.Socket],
                    _ phrase: Kraken.Nodes.Phrase) -> Self
  {
    Self(id: "game.\(id)",
         title: title,
         category: .events,
         summary: summary,
         inputs: inputs,
         outputs: [.flow("then", "Then")],
         phrase: phrase)
  }
}

extension Kraken.Nodes.Library
{
  static let keys = [
    "Space",
    "E",
    "F",
    "Q",
    "R",
    "W",
    "A",
    "S",
    "D",
    "Up",
    "Down",
    "Left",
    "Right",
    "Shift",
    "Ctrl",
    "Alt",
    "Tab",
    "Enter",
    "Mouse1",
    "Mouse2",
    "PadSouth",
    "PadEast",
    "PadWest",
    "PadNorth",
    "PadL1",
    "PadR1",
  ]

  // MARK: when things happen

  static let events: [Kraken.Nodes.Design] = [
    .event("start",
           "On Start",
           "once, when the game begins",
           .event(.start, "@then")).momentary,
    .event("frame",
           "Every Frame",
           "again and again, once for each frame",
           .event(.frame, "@then")),
    .event("pressed",
           "Key Pressed",
           "the moment a key goes down",
           [.choice("key", "Key", keys)],
           .event(.frame, "if frame.wasPressed(Key($key))\n{\n@then\n}")).momentary,
    .event("held",
           "Key Held",
           "every frame that a key is down",
           [.choice("key", "Key", keys)],
           .event(.frame, "if frame.isHeld(Key($key))\n{\n@then\n}")),
    .event("touched",
           "On Touch",
           "the moment it touches the thing you pick, or touches anything if you pick nothing",
           [
             .entity(),
             .entity("other", "Touches"),
           ],
           .watching(["private var isTouching# = false"],
                     """
                     let touches# = touching($entity, $other)
                     defer { isTouching# = touches# }
                     if touches#, !isTouching#
                     {
                     @then
                     }
                     """)).momentary,
    .event("every",
           "Every So Often",
           "again each time some seconds have passed",
           [.number("seconds",
                    "Seconds",
                    1,
                    in: 0 ... 60)],
           .watching(["private var waited# = 0.0"],
                     """
                     waited# += frame.delta
                     if waited# >= $seconds
                     {
                     waited# = 0
                     @then
                     }
                     """)).momentary,
    .event("clipEvent",
           "During Clip Event",
           "while a clip passes a named stretch, such as a swing that can hit",
           [
             .entity(),
             .text("event", "Event", "hit"),
           ],
           .event(.frame, "if $entity.isIn($event)\n{\n@then\n}")),
  ]

  // MARK: what decides

  static let logic: [Kraken.Nodes.Design] = [
    .init(id: "game.branch",
          title: "Branch",
          category: .logic,
          summary: "goes one way or the other",
          inputs: [
            .flow("run", "Run"),
            .flag("condition", "If"),
          ],
          outputs: [
            .flow("yes", "Yes"),
            .flow("no", "No"),
          ],
          phrase: .step("if $condition\n{\n@yes\n}\nelse\n{\n@no\n}")),
    .init(id: "game.sequence",
          title: "Sequence",
          category: .logic,
          summary: "does one thing, then the next",
          inputs: [.flow("run", "Run")],
          outputs: [
            .flow("first", "First"),
            .flow("second", "Second"),
            .flow("third", "Third"),
          ],
          phrase: .step("@first\n@second\n@third")),
    .init(id: "game.once",
          title: "Only Once",
          category: .logic,
          summary: "lets the flow through a single time",
          inputs: [.flow("run", "Run")],
          outputs: [.flow("then", "Then")],
          phrase: .remembering(["private var isDone# = false"], "if !isDone#\n{\nisDone# = true\n@then\n}"),
          isMoment: true),
    .init(id: "game.cooldown",
          title: "Cooldown",
          category: .logic,
          summary: "lets the flow through again only after a rest",
          inputs: [
            .flow("run", "Run"),
            .number("seconds",
                    "Seconds",
                    1,
                    in: 0 ... 60),
          ],
          outputs: [.flow("then", "Then")],
          phrase: .remembering(["private var ready# = 0.0"],
                               "if frame.time >= ready#\n{\nready# = frame.time + $seconds\n@then\n}"),
          isMoment: true),
    .init(id: "game.wait",
          title: "Wait",
          category: .logic,
          summary: "carries on after some seconds",
          inputs: [
            .flow("run", "Run"),
            .number("seconds",
                    "Seconds",
                    1,
                    in: 0 ... 60),
          ],
          outputs: [.flow("then", "Then")],
          phrase: .step("later(frame.time + $seconds)\n{ [unowned self] frame in\n@then\n}")),
    .init(id: "game.repeat",
          title: "Repeat",
          category: .logic,
          summary: "does something a number of times at once",
          inputs: [
            .flow("run", "Run"),
            .whole("count",
                   "Times",
                   3,
                   in: 1 ... 100),
          ],
          outputs: [
            .flow("each", "Each"),
            .flow("then", "Then"),
          ],
          phrase: .step("for _ in 0 ..< max($count, 0)\n{\n@each\n}\n@then")),
    .init(id: "game.both",
          title: "And / Or",
          category: .logic,
          summary: "puts two conditions together",
          inputs: [
            .choice("operation", "", [
              "and",
              "or",
              "not",
            ]),
            .flag("a", "A"),
            .flag("b", "B"),
          ],
          outputs: [.flag("flag", "Result")],
          phrase: .choice("operation", [
            "and": "($a && $b)",
            "or": "($a || $b)",
            "not": "!$a",
          ])),
  ]

  // MARK: what it does

  static let actions: [Kraken.Nodes.Design] = [
    .action("place",
            "Set Position",
            .actions,
            "puts something somewhere at once",
            [
              .entity(),
              .vector("position", "Position"),
            ],
            "$entity.position = $position"),
    .motion("move",
            "Move By",
            "moves something at a steady speed, and after On Start or a key press it keeps moving",
            [.vector("speed", "Speed")],
            frame: "$entity.move(by: $speed * frame.delta)",
            once: "keepMoving($entity, at: $speed)"),
    .motion("spin",
            "Turn By",
            "spins something at a steady speed in degrees a second, and after On Start or a key press it keeps spinning",
            [.vector("speed", "Speed", SIMD3(0, 90, 0))],
            frame: "$entity.turn(by: $speed * frame.delta)",
            once: "keepTurning($entity, at: $speed)"),
    .action("velocity",
            "Set Velocity",
            .actions,
            "sends a body off at a speed",
            [
              .entity(),
              .vector("velocity", "Velocity"),
            ],
            "$entity.velocity = $velocity"),
    .action("push",
            "Push",
            .actions,
            "knocks a body",
            [
              .entity(),
              .vector("impulse", "Push", SIMD3(0, 5, 0)),
            ],
            "$entity.push($impulse)"),
    .motion("steer",
            "Walk Toward",
            "walks something along the ground to a place at a speed, and stops there",
            [
              .vector("place", "Place"),
              .number("speed",
                      "Speed",
                      2,
                      in: 0 ... 20),
            ],
            frame: "walk($entity, to: $place, at: $speed)",
            once: "keepWalking($entity, to: $place, at: $speed)"),
    .action("show",
            "Show or Hide",
            .actions,
            "shows something or takes it out of sight",
            [
              .entity(),
              .flag("shown", "Shown", true),
            ],
            "$entity.isVisible = $shown"),
    .action("clip",
            "Play Clip",
            .actions,
            "plays one of a character's clips",
            [
              .entity(),
              .text("clip", "Clip", "idle"),
              .number("fade",
                      "Fade",
                      0.12,
                      in: 0 ... 2),
              .number("speed",
                      "Speed",
                      1,
                      in: 0 ... 4),
              .flag("loop", "Loop"),
            ],
            "$entity.play($clip, fade: $fade, speed: $speed, loop: $loop)"),
    .action("limp",
            "Go Limp",
            .actions,
            "lets a character fall like a doll",
            [
              .entity(),
              .vector("push", "Push"),
            ],
            "$entity.goLimp(push: $push)"),
    .action("sound",
            "Play Sound",
            .actions,
            "plays a sound, from a place in the world when it is given one",
            [
              .text("file", "File"),
              .entity("from", "From"),
              .number("volume",
                      "Volume",
                      1,
                      in: 0 ... 2),
              .number("pitch",
                      "Pitch",
                      1,
                      in: 0.5 ... 2),
            ],
            "game.sound($file, at: $from.position, volume: $volume, pitch: $pitch)"),
    .action("music",
            "Play Music",
            .actions,
            "plays music until something else does",
            [
              .text("file", "File"),
              .number("volume",
                      "Volume",
                      1,
                      in: 0 ... 2),
              .number("fade",
                      "Fade",
                      1,
                      in: 0 ... 10),
            ],
            "game.music($file, volume: $volume, fade: $fade)"),
    .action("hitStop",
            "Hit Stop",
            .actions,
            "holds time for a blink, so a hit is felt",
            [.number("seconds",
                     "Seconds",
                     0.08,
                     in: 0 ... 0.5)],
            "game.hitStop($seconds)"),
    .action("shake",
            "Shake Camera",
            .actions,
            "shakes the camera",
            [.number("amount",
                     "Amount",
                     0.3,
                     in: 0 ... 2)],
            "game.shake($amount)"),
    .action("strike",
            "Lightning",
            .actions,
            "lets lightning strike",
            [],
            "game.strike()"),
    .action("flash",
            "Flash Screen",
            .actions,
            "tints the edges of the screen for a moment",
            [
              .color("color", "Color", SIMD3(1, 1, 1)),
              .number("amount",
                      "Amount",
                      0.5,
                      in: 0 ... 1),
            ],
            "flash($color, $amount)"),
    .action("say",
            "Show Text",
            .actions,
            "shows a line of text at the top left of the screen",
            [.text("text", "Text", "Hello")],
            "game.hud.caption = $text"),
    .action("spawn",
            "Spawn",
            .actions,
            "puts a model from the asset library, or from a file beside the scene, into the game",
            [
              .model(),
              .vector("place", "Place"),
            ],
            "game.spawn($model, at: $place)"),
    .action("despawn",
            "Take Out",
            .actions,
            "takes something the game spawned out of it again",
            [.entity()],
            "$entity.despawn()"),
    .action("save",
            "Save Game",
            .actions,
            "saves the game, over the save that has this name already",
            [.text("name", "Name", "Save")],
            "game.save($name)"),
    .action("end",
            "End Game",
            .actions,
            "stops the game",
            [],
            "game.stop()"),
  ]

  // MARK: what it knows

  static let state: [Kraken.Nodes.Design] = [
    .value("self",
           "This One",
           .state,
           "what the graph is on",
           .entity(),
           "entity"),
    .value("find",
           "Something Else",
           .state,
           "anything in the scene, by its path",
           [.text("path", "Path")],
           .entity(),
           "found($path)"),
    .value("where",
           "Position Of",
           .state,
           "where something is",
           [.entity()],
           .vector("vector", "Position"),
           "$entity.position"),
    .value("velocityOf",
           "Velocity Of",
           .state,
           "how fast something goes, and which way",
           [.entity()],
           .vector("vector", "Velocity"),
           "$entity.velocity"),
    .value("distance",
           "Distance",
           .state,
           "how far apart two things are",
           [
             .entity("a", "A"),
             .entity("b", "B"),
           ],
           .number("number", "Distance"),
           "$a.position.distance(to: $b.position)"),
    .value("touches",
           "Touches",
           .state,
           "whether two things touch right now",
           [
             .entity("a", "A"),
             .entity("b", "B"),
           ],
           .flag("flag", "Touches"),
           "touching($a, $b)"),
    .value("clipDone",
           "Clip Is Done",
           .state,
           "whether a character's clip has played to its end",
           [.entity()],
           .flag("flag", "Done"),
           "$entity.clipDone"),
    .value("held",
           "Key Is Down",
           .state,
           "whether a key is down right now",
           [.choice("key", "Key", keys)],
           .flag("flag", "Down"),
           "frame.isHeld(Key($key))"),
    .value("sticks",
           "Move Keys",
           .state,
           "which way the player steers, from WASD or the left stick",
           .vector("vector", "Way"),
           "steering(frame)"),
    .value("time",
           "Game Time",
           .state,
           "seconds since the game began",
           .number("number", "Seconds"),
           "frame.time"),
    .value("chance",
           "Chance",
           .state,
           "a new number by chance each time",
           [
             .number("low", "Low", 0),
             .number("high", "High", 1),
           ],
           .number("number", "Number"),
           "Double.random(in: min($low, $high) ... max($low, $high))"),
    .value("get",
           "Get Value",
           .state,
           "a number the game remembers by name",
           [.text("name", "Name", "score")],
           .number("number", "Number"),
           "game.values[$name, default: 0]"),
    .action("set",
            "Set Value",
            .state,
            "remembers a number by name, which every graph can read",
            [
              .text("name", "Name", "score"),
              .number("value", "Value"),
            ],
            "game.values[$name] = $value"),
    .action("add",
            "Add to Value",
            .state,
            "adds to a number the game remembers",
            [
              .text("name", "Name", "score"),
              .number("value", "Amount", 1),
            ],
            "game.values[$name, default: 0] += $value"),
    .action("bar",
            "Show Bar",
            .state,
            "shows a number as a bar at the top of the screen",
            [
              .text("label", "Label", "Health"),
              .number("value",
                      "Value",
                      1,
                      in: 0 ... 1),
              .color("color", "Color", SIMD3(0.7, 0.1, 0.1)),
            ],
            "show(bar: $label, $value, $color)"),
  ]
}
