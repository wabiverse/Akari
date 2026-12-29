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
import SwiftCrossUI

#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// Everything about animating a character in one column: which character, the picked bone, the saved poses, the clips
  /// and every setting. The properties show it as their animation tab, which is always there in the animation workspace.
  /// The strips over and under the viewport have the posing tools.
  @MainActor
  struct AnimationBrowser: View
  {
    @State private var layout: Layout
    @State private var inspector: Inspector
    let job: RenderJob
    let width: Double

    init(layout: Layout,
         job: RenderJob,
         width: Double)
    {
      _layout = State(wrappedValue: layout)
      _inspector = State(wrappedValue: layout.inspector)
      self.job = job
      self.width = width
    }

    var body: some View
    {
      VStack(alignment: .leading, spacing: 0)
      {
        // The list is kept up to date only in the animation workspace.
        if layout.tab == .animation,
           layout.characters.count > 1 || inspector.character == nil && !layout.characters.isEmpty
        {
          PropertiesPanel("Characters")
          {
            ForEach(layout.characters, id: \.self)
            { path in
              CharacterRow(path: path,
                           selected: inspector.character?.root == path)
              { layout.select([path]) }
            }
          }
          .padding([.horizontal, .top], AnimationProperties.inset)
        }

        if inspector.character == nil
        {
          PropertiesPanel("Add a Character")
          {
            Properties.row("") { PanelButton("Open Assets") { layout.open(.assets) } }
            Properties.row("") { PanelButton("Add Human Rig") { layout.add(.human) } }
            Properties.row("") { PanelButton("Add Bone") { layout.add(.armature) } }
          }
          .padding(AnimationProperties.inset)
          Spacer()
        }
        else
        {
          // The rows fill this panel, not the area around it.
          AnimationProperties(inspector: inspector,
                              job: job,
                              width: width - Double(AnimationProperties.inset * 2))
            .propertyColumns(in: max(Int(width), Properties.narrowest))
        }
      }
      .frame(width: width, alignment: .leading)
      .background(Properties.region)
    }
  }

  /// A character of the scene, shown by name and lit while it is the one selected.
  @MainActor
  struct CharacterRow: View
  {
    let path: String
    let selected: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View
    {
      HStack(spacing: 8)
      {
        Text(String(path.split(separator: "/").last ?? ""))
          .font(Properties.font)
          .foregroundColor(Properties.text)
        Spacer()
      }
      .padding(.horizontal, 6)
      .frame(height: Double(Properties.rowHeight))
      .background(RoundedRectangle(cornerRadius: 4)
        .fill(selected ? Properties.accent : hovered ? Properties.fieldHover : Properties.field))
      .onHover { hovered = $0 }
      .onTapGesture { action() }
    }
  }

  /// A usd skel character's animation. While posing it starts with the picked bone, and otherwise with the clips.
  @MainActor
  struct AnimationProperties: View
  {
    @State private var inspector: Inspector
    @State private var job: RenderJob
    @State private var posing: PoseSession
    @State private var rigging: RigSession
    @State private var preview: ClipPreview
    @State private var thumbnails = PoseThumbnails.shared
    @State private var loops = true
    @State private var poseName = PoseLibrary.standardName
    @State private var clipName = Self.standardClip
    private static let standardClip = "Posed_Clip"
    /// The space around the panels, the same as in every other tab.
    static let inset = 6
    @State private var branch = false
    @State private var chainFilter = ""
    @State private var clipFilter = ""
    let width: Double

    init(inspector: Inspector,
         job: RenderJob,
         width: Double)
    {
      self.width = width
      _inspector = State(wrappedValue: inspector)
      _job = State(wrappedValue: job)
      let posing = inspector.layout?.posing ?? PoseSession()
      posing.job = job
      _posing = State(wrappedValue: posing)
      _rigging = State(wrappedValue: posing.rigging)
      _preview = State(wrappedValue: inspector.layout?.clipPreview ?? ClipPreview())
    }

    var body: some View
    {
      if let character = inspector.character
      {
        PropertiesScroll
        {
          VStack(alignment: .leading, spacing: 4)
          {
            details(character)
          }
          .padding(Self.inset)
        }
      }
    }

    private func posingThis(_ character: Animation.Character) -> Bool
    {
      posing.isActive && posing.character?.root == character.root
    }

    /// Shows how the character's chains swing. Dragging a slider swings the chains live in pose
    /// mode, and the scene is written once, as one undo step, when the drag ends.
    private func kawaii(_ character: Animation.Character) -> some View
    {
      PropertiesPanel("Kawaii Physics", expanded: false)
      {
        Properties.check("Swing While Playing",
                         preview.$swings,
                         fallback: true)
        Properties.check("Swing While Posing",
                         posing.$physics,
                         fallback: true)
        ChainList(chains: character.chains,
                  filter: $chainFilter,
                  selected: posing.chainSelected,
                  picking: posing.pickingChain,
                  width: width - 16,
                  select: { posing.chainSelected = $0 },
                  add: { inspector.layout?.pickChain(for: character) },
                  remove:
                  {
                    guard character.chains.indices.contains(posing.chainSelected) else { return }

                    inspector.layout?.removeChain(posing.chainSelected, of: character)
                  })

        let index = min(posing.chainSelected, character.chains.count - 1)
        if character.chains.indices.contains(index)
        {
          let chain = character.chains[index]
          ChainRows(chain: chain,
                    index: index,
                    posing: posing)
          {
            commit(chain: index,
                   of: character)
          }
          if chain.strands > 1
          {
            Properties.check("Hold Strands Together",
                             Binding(get: { chain.isLinked },
                                     set: { inspector.layout?.linkChain(index, of: character, $0) }),
                             fallback: true)
          }
        }
      }
    }

    /// Shows the clips as pictures. A click plays a clip and lights it blue, Tab then opens it into the avars to be
    /// shaped in pose mode, and an alt click lets it go.
    private func clipTiles(_ character: Animation.Character,
                           expanded: Bool) -> some View
    {
      PropertiesPanel("Clips", expanded: expanded)
      {
        if clips(of: character).isEmpty
        {
          Properties.note("no clips yet")
        }

        let words = clipFilter.trimmingCharacters(in: .whitespaces).lowercased()
        let shown = clips(of: character).filter { words.isEmpty || $0.name.lowercased().contains(words) }
        let items = shown.map
        { clip in
          ThumbnailItem(key: clip.path,
                        title: clip.name,
                        detail: String(format: "%.2f s", clip.seconds(character.timeCodesPerSecond)),
                        file: thumbnails.urls[clip.path],
                        rendering: thumbnails.pending.contains(clip.path),
                        lit: preview.isPicked(clip))
        }
        ThumbnailGrid(items: items,
                      width: width,
                      picture: { thumbnails.pictures[$0] }) { click(shown[$0], of: character) }
        if !words.isEmpty, shown.isEmpty { Properties.note("no clip matches") }

        SearchField(text: $clipFilter,
                    width: max(width - 12, 80))
        clipRows(character)
      }
    }

    /// How a clicked clip plays, and while posing the clip that the pose bakes into.
    private func clipRows(_ character: Animation.Character) -> some View
    {
      Group
      {
        Properties.row("Speed")
        {
          Dropdown(options: PlaybackSpeed.allCases,
                   selection: job.playbackSpeedChoice,
                   fallback: .normal)
        }
        Properties.check("Loop Clip",
                         $loops,
                         fallback: true)
        if posingThis(character), let edited = posing.edited
        {
          Properties.row("Editing")
          {
            PanelButton("Save \(edited.name)",
                        accent: true) { posing.saveClip() }
          }
        }
        if posingThis(character)
        {
          Properties.row("New Clip") { TextLine(text: $clipName, fallback: Self.standardClip) }
          Properties.row("")
          {
            PanelButton("Bake Frames \(job.frameStart) to \(job.frameEnd)",
                        accent: true) { posing.bake(clipName) }
          }
        }
      }
    }

    @ViewBuilder
    private func details(_ character: Animation.Character) -> some View
    {
      if posingThis(character), rigging.work != .pose
      {
        if rigging.work == .bones { BoneEditor(posing: posing) } else { WeightControls(posing: posing) }
        BoneUses(posing: posing)
        SkinControls(posing: posing, expanded: true)
        DisplayControls(posing: posing)
      }
      else if posingThis(character)
      {
        // A character with no mesh yet needs one before anything else.
        if posing.rig?.meshes.isEmpty == true { SkinControls(posing: posing, expanded: true) }
        // The picked bone and the poses are what changes from moment to moment, so everything under them starts closed.
        PoseControls(posing: posing)
        PoseLibrary(posing: posing,
                    thumbnails: thumbnails,
                    width: width,
                    name: $poseName,
                    branch: $branch)
        clipTiles(character, expanded: false)
        RetimeControls(posing: posing,
                       job: job)
        if posing.body != nil { BodyControls(posing: posing) }
        BoneUses(posing: posing)
        kawaii(character)
        if posing.rig?.meshes.isEmpty == false { SkinControls(posing: posing, expanded: false) }
        DisplayControls(posing: posing)
        about(character, expanded: false)
      }
      else
      {
        about(character, expanded: true)
        // A touch screen would lay out every picture at once, so it lists the clips by name.
        if Lib.FormFactor.isTouch { clipList(character) } else { clipTiles(character, expanded: true) }
        moments(character)
        if let layout = inspector.layout
        {
          FootPlantPanel(layout: layout,
                         character: character)
          RetargetPanel(layout: layout,
                        character: character)
        }
        kawaii(character)
      }
    }

    private func about(_ character: Animation.Character,
                       expanded: Bool) -> some View
    {
      PropertiesPanel("Character", expanded: expanded)
      {
        Properties.row("Name") { label(character.name) }
        Properties.row("Joints") { label("\(character.joints.count)") }
        Properties.row("Clips") { label("\(clips(of: character).count)") }
        Properties.row("")
        {
          if posingThis(character)
          {
            PanelButton("Set Up Rig") { posing.setUpRig() }
          }
          else
          {
            // This does the same as Tab, so the clip being previewed is the one that opens for posing.
            PanelButton("Pose", accent: true)
            {
              inspector.layout?.open(.animation)
              if let layout = inspector.layout { layout.enterPose() } else { posing.start(character) }
            }
          }
        }
      }
    }

    private func clipList(_ character: Animation.Character) -> some View
    {
      PropertiesPanel("Clips")
      {
        if clips(of: character).isEmpty
        {
          Properties.note("this character has no clips yet")
        }

        ForEach(clips(of: character), id: \.path)
        { clip in
          ClipRow(clip: clip,
                  seconds: clip.seconds(character.timeCodesPerSecond),
                  playing: preview.isPicked(clip))
          { click(clip, of: character) }
        }
      }
    }

    @ViewBuilder
    private func moments(_ character: Animation.Character) -> some View
    {
      if let clip = preview.picked(on: character) ?? character.clips.first(where: { $0.path == character.bound })
      {
        PropertiesPanel("Moments", expanded: !clip.moments.isEmpty)
        {
          if clip.moments.isEmpty
          {
            Properties.note("\(clip.name) names no moments")
          }

          ForEach(clip.moments, id: \.self)
          { moment in
            Properties.row(moment.name)
            {
              PanelButton(String(format: "%.2f to %.2f s",
                                 moment.start,
                                 moment.end))
              {
                jump(to: moment,
                     in: clip,
                     rate: character.timeCodesPerSecond)
              }
            }
          }

          Properties.row("") { PanelButton("Keep as Default") { keep(clip, of: character) } }
          Properties.note("plays \(clip.name) when the scene opens")
        }
      }
    }

    private func label(_ text: String) -> some View
    {
      Text(text)
        .font(Properties.font)
        .foregroundColor(Properties.text)
    }

    /// The clips an animator picks from, leaving out the avars' own animation.
    private func clips(of character: Animation.Character) -> [Animation.Clip]
    {
      character.clips.filter { !$0.path.hasSuffix("/" + Posing.animationName) }
    }

    /// Whether a click lets go of the picked clip. On a Mac that takes holding alt, and elsewhere it takes a second tap
    /// on the lit tile.
    private func letsGo(_ clip: Animation.Clip) -> Bool
    {
      #if os(macOS)
        NSEvent.modifierFlags.contains(.option)
      #else
        preview.isPicked(clip)
      #endif
    }

    /// Plays the clicked clip, or lets go of the picked one when the click asks for that.
    private func click(_ clip: Animation.Clip,
                       of character: Animation.Character)
    {
      if letsGo(clip)
      {
        if preview.isPicked(clip) { preview.clear() }
        return
      }
      play(clip, of: character)
    }

    /// Plays a clip on the character from its first key, looping over just that clip. The clip goes straight to the
    /// renderer and nothing is written to the stage, so another clip shows at once.
    private func play(_ clip: Animation.Clip,
                      of character: Animation.Character)
    {
      // Pose mode shows the avars, so playing a clip leaves pose mode first.
      if posingThis(character) { posing.stop() }

      preview.pick(clip, of: character)

      if loops
      {
        job.frameStart = Int(clip.start.rounded(.down))
        job.frameEnd = Int(clip.end.rounded(.up))
      }

      guard let timeline = inspector.layout?.keyframes.timeline else { return }

      timeline.seek(to: Int(clip.start.rounded(.down)))
      if !timeline.isPlaying { timeline.toggle() }
    }

    /// Moves to a moment's first frame and holds there so it can be looked at.
    private func jump(to moment: Animation.Moment,
                      in clip: Animation.Clip,
                      rate: Double)
    {
      guard let timeline = inspector.layout?.keyframes.timeline else { return }

      if timeline.isPlaying { timeline.toggle() }
      timeline.seek(to: Int((clip.start + moment.start * rate).rounded()))
    }

    /// Writes what a chain slider tried into the scene as one undo step, and keeps it in the shown character so nothing
    /// has to be read again.
    private func commit(chain index: Int,
                        of character: Animation.Character)
    {
      guard let settings = posing.chainTrials[index] else { return }

      inspector.layout?.checkpoint("Kawaii Chain")

      let engine = inspector.hydra
      engine.performOnFrameQueue
      {
        Animation.setChain(engine.stage,
                           skeleton: character.skeleton,
                           index: index,
                           settings: settings)
      }
      // This is queued behind the write, so the swing reads the chain back from the scene as it now stands.
      posing.endTrial(index)

      if inspector.character?.root == character.root,
         let chains = inspector.character?.chains,
         index < chains.count,
         chains[index].settings != settings
      {
        inspector.character?.chains[index].settings = settings
      }
    }

    /// Writes the clip into the scene as the one the character starts in, as one undo step.
    private func keep(_ clip: Animation.Clip,
                      of character: Animation.Character)
    {
      inspector.layout?.checkpoint("Keep Clip")

      let engine = inspector.hydra
      engine.performOnFrameQueue
      { [inspector] in
        Animation.keep(engine.stage,
                       skeleton: character.skeleton,
                       clip: clip.path)

        DispatchQueue.main.async { inspector.load(inspector.path) }
      }
    }
  }

  /// Shows one kawaii chain's name and strands, then a slider for each way it swings. Dragging a slider tries its value
  /// live, and the scene is written once the drag ends.
  @MainActor
  struct ChainRows: View
  {
    let chain: Animation.Chain
    let index: Int
    let posing: PoseSession
    let ended: () -> Void

    /// How far each setting runs, in the order of `Animation.Chain.names`.
    private static let ranges: [(range: ClosedRange<Double>, step: Double)] = [
      (0 ... 1, 0.01),
      (0 ... 1, 0.01),
      (0 ... 0.5, 0.005),
      (0 ... 180, 1),
      (0 ... 1, 0.01),
      (0 ... 1, 0.01),
      (0 ... 1, 0.01),
    ]

    /// The values the sliders show, using the value being tried while a slider is dragged.
    private var settings: [Double]
    {
      posing.chainTrials[index] ?? chain.settings
    }

    var body: some View
    {
      VStack(alignment: .leading, spacing: 2)
      {
        Properties.row(chain.title)
        {
          Text(chain.strands == 1 ? "1 strand" : "\(chain.strands) strands")
            .font(Properties.font)
            .foregroundColor(Properties.label)
        }
        ForEach(Array(Animation.Chain.names.enumerated()), id: \.offset)
        { k, name in
          Properties.slider(name,
                            Binding(get: { k < settings.count ? settings[k] : 0 },
                                    set: { value in
                                      var tried = settings
                                      guard k < tried.count, tried[k] != value else { return }

                                      tried[k] = value
                                      posing.tryChain(index, settings: tried)
                                    }),
                            in: Self.ranges[min(k, Self.ranges.count - 1)].range,
                            step: Self.ranges[min(k, Self.ranges.count - 1)].step,
                            ended: ended,
                            fallback: Animation.Chain.standard[k])
          { k == 3 ? String(format: "%.0f°", $0) : String(format: "%.3f", $0) }
        }
      }
    }
  }

  /// Shows the chains a character swings as a list. The lit chain is the one whose settings show. The + button picks a
  /// mesh in the viewport with the eyedropper to give it physics, and the - button removes the lit chain. The field
  /// under the list narrows it to the chains whose names contain what is typed.
  @MainActor
  struct ChainList: View
  {
    let chains: [Animation.Chain]
    let filter: Binding<String>
    let selected: Int
    let picking: Bool
    let width: Double
    let select: (Int) -> Void
    let add: () -> Void
    let remove: () -> Void

    private var shown: [Int]
    {
      let words = filter.wrappedValue.trimmingCharacters(in: .whitespaces).lowercased()
      return chains.indices.filter
      {
        words.isEmpty
          || chains[$0].title.lowercased().contains(words)
          || chains[$0].root.lowercased().contains(words)
      }
    }

    var body: some View
    {
      let list = max(width - 26, 80)
      return VStack(alignment: .leading, spacing: 4)
      {
        HStack(alignment: .top, spacing: 4)
        {
          VStack(alignment: .leading, spacing: 1)
          {
            ForEach(shown, id: \.self)
            { i in
              ChainItem(title: chains[i].title,
                        detail: chains[i].strands == 1 ? "" : "\(chains[i].strands) strands",
                        lit: i == selected,
                        width: list - 4) { select(i) }
            }
            if shown.isEmpty
            {
              Text(chains.isEmpty ? "" : "no chain matches")
                .font(Properties.font)
                .foregroundColor(Properties.label)
                .padding(.horizontal, 6)
                .frame(width: list - 4,
                       height: Double(Properties.rowHeight),
                       alignment: .leading)
            }
          }
          .padding(2)
          .frame(width: list,
                 alignment: .topLeading)
          .background(RoundedRectangle(cornerRadius: 4).fill(Properties.menu))

          VStack(spacing: 2)
          {
            ListSignButton(minus: false,
                           lit: picking,
                           action: add)
            ListSignButton(minus: true,
                           lit: false,
                           action: remove)
          }
        }

        SearchField(text: filter,
                    width: list)
      }
    }
  }

  /// A chain in the physics list, lit blue while its settings show.
  @MainActor
  struct ChainItem: View
  {
    let title: String
    let detail: String
    let lit: Bool
    let width: Double
    let action: () -> Void

    @State private var hovered = false

    var body: some View
    {
      HStack(spacing: 6)
      {
        Text(title)
          .font(Properties.font)
          .foregroundColor(Properties.text)
        Spacer()
        if !detail.isEmpty
        {
          Text(detail)
            .font(Properties.font)
            .foregroundColor(Properties.label)
        }
      }
      .padding(.horizontal, 6)
      .frame(width: width,
             height: Double(Properties.rowHeight))
      .background(RoundedRectangle(cornerRadius: 3)
        .fill(lit ? Properties.accent : hovered ? Properties.fieldHover : Color.clear))
      .onHover { hovered = $0 }
      .onTapGesture { action() }
    }
  }

  /// The + or - button beside a list, drawn as lines and lit while the action it started is waiting.
  @MainActor
  struct ListSignButton: View
  {
    let minus: Bool
    let lit: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View
    {
      ListSign(minus: minus)
        .stroke(Properties.text, style: StrokeStyle(width: 1.4))
        .frame(width: 10, height: 10)
        .frame(width: 22, height: Double(Properties.rowHeight))
        .background(RoundedRectangle(cornerRadius: 4)
          .fill(lit ? Properties.accent : hovered ? Properties.fieldHover : Properties.field))
        .tip(minus ? "Remove" : "Add")
        .onHover { hovered = $0 }
        .onTapGesture { action() }
    }
  }

  /// Draws a plus or a minus across a square.
  struct ListSign: Shape
  {
    let minus: Bool

    nonisolated func path(in b: Path.Rect) -> Path
    {
      let side = min(b.width, b.height)
      let x = b.x + (b.width - side) / 2
      let y = b.y + (b.height - side) / 2
      let across = Path()
        .move(to: SIMD2(x, y + side / 2))
        .addLine(to: SIMD2(x + side, y + side / 2))
      guard !minus else { return across }

      return across.addSubpath(Path()
        .move(to: SIMD2(x + side / 2, y))
        .addLine(to: SIMD2(x + side / 2, y + side)))
    }
  }

  /// A clip in the list, showing its name and length, lit while it plays.
  @MainActor
  struct ClipRow: View
  {
    let clip: Animation.Clip
    let seconds: Double
    let playing: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View
    {
      HStack(spacing: 8)
      {
        Text(playing ? "▶" : " ")
          .font(.system(size: 9))
          .foregroundColor(Properties.text)
          .frame(width: 12)
        Text(clip.name)
          .font(Properties.font)
          .foregroundColor(Properties.text)
          .frame(minWidth: 0.0, maxWidth: .infinity, alignment: .leading)
        Text(String(format: "%.2f s", seconds))
          .font(Properties.font)
          .foregroundColor(Properties.label)
      }
      .padding(.horizontal, 6)
      .frame(height: Double(Properties.rowHeight))
      .background(RoundedRectangle(cornerRadius: 4)
        .fill(playing ? Properties.accent : hovered ? Properties.fieldHover : Properties.field))
      .onHover { hovered = $0 }
      .onTapGesture { action() }
    }
  }

  /// A tile of the library: a rendered picture of a clip or a pose with its name under it, lit while it plays. The
  /// picture comes decoded from the thumbnails' cache, so a tile that shows again reads nothing from disk.
  @MainActor
  struct ThumbnailTile: View
  {
    /// The side length of the tile's picture.
    let size: Double
    let title: String
    let detail: String
    let picture: PoseThumbnails.Picture?
    /// Whether the tile's picture is still being rendered.
    let rendering: Bool
    let lit: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View
    {
      VStack(spacing: 3)
      {
        ZStack
        {
          RoundedRectangle(cornerRadius: 4)
            .fill(Color(srgbWhite: 0.12))
          if let picture
          {
            SwiftCrossUI.Image(picture)
              .resizable()
              .frame(width: size,
                     height: size)
          }
          else
          {
            Text(rendering ? "rendering" : "no picture")
              .font(Properties.font)
              .foregroundColor(Properties.label)
          }
        }
        .frame(width: size,
               height: size)
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 6)
          .fill(lit ? Properties.accent : hovered ? Properties.fieldHover : Properties.field))
        Text(title)
          .font(Properties.font)
          .foregroundColor(Properties.text)
          .frame(width: size + 6)
        if !detail.isEmpty
        {
          Text(detail)
            .font(Properties.font)
            .foregroundColor(Properties.label)
            .frame(width: size + 6)
        }
      }
      .onHover { hovered = $0 }
      .onTapGesture { action() }
    }
  }

  /// One or two small text buttons under a tile, such as edit and remove, lit under the pointer.
  @MainActor
  struct TileActions: View
  {
    let first: String
    let second: String?
    /// The index of the button that was pressed, with 0 for the first.
    let action: (Int) -> Void

    @State private var hovered: Int?

    var body: some View
    {
      HStack(spacing: 10)
      {
        word(first, 0)
        if let second { word(second, 1) }
      }
    }

    private func word(_ text: String,
                      _ index: Int) -> some View
    {
      Text(text)
        .font(Properties.font)
        .foregroundColor(hovered == index ? Properties.text : Properties.label)
        .onHover { hovered = $0 ? index : hovered == index ? nil : hovered }
        .onTapGesture { action(index) }
    }
  }

  /// A line of text as wide as a control.
  @MainActor
  struct TextLine: View
  {
    let text: Binding<String>
    /// The text its right-click menu resets to.
    let fallback: String?
    @Environment(\.controlWidth) private var ownControlWidth

    init(text: Binding<String>,
         fallback: String? = nil)
    {
      self.text = text
      self.fallback = fallback
    }

    var body: some View
    {
      #if os(macOS)
        NativeTextField(text: text,
                        width: Double(ownControlWidth ?? Properties.controlWidth),
                        fallback: fallback)
      #else
        TextField("", text: text)
          .font(Properties.font)
          .frame(width: Double(ownControlWidth ?? Properties.controlWidth))
      #endif
    }
  }

  /// Shows the picked bones and the active bone's avars at the playhead, with a diamond on the ones keyed there, and
  /// its ik. Every avar is a slider that is dragged live and keyed as one undo step when the drag ends.
  @MainActor
  struct PoseControls: View
  {
    @State private var posing: PoseSession

    init(posing: PoseSession)
    {
      _posing = State(wrappedValue: posing)
    }

    var body: some View
    {
      PropertiesPanel("Bone")
      {
        if posing.bone == nil { Properties.note("click a bone to pose it") }
        if let rig = posing.rig, let bone = posing.bone
        {
          Group
          {
            Properties.row(posing.picked.count > 1 ? "Bones" : "Bone")
            {
              Text(posing.picked.count > 1 ? "\(rig.label(bone)) and \(posing.picked.count - 1) more" : rig.label(bone))
                .font(Properties.font)
                .foregroundColor(Properties.text)
            }
            ForEach(Posing.jointChannels, id: \.self)
            { channel in
              avar(channel,
                   range: range(of: channel,
                                rig,
                                bone),
                   step: channel.hasPrefix("r") ? 0.5 : channel == "size" ? 0.01 : 0.001)
            }
            Properties.row("")
            {
              ControlWidthReader
              { room in
                let share = Double(room - 4) / 2
                HStack(spacing: 4)
                {
                  PanelButton("Unkey", width: share) { posing.unkeyBone() }
                  PanelButton("Reset", width: share)
                  {
                    posing.resetBone(rotation: true,
                                     translation: true)
                  }
                }
              }
            }
          }

          if rig.parents[bone] >= 0, rig.parents[rig.parents[bone]] >= 0
          {
            Group
            {
              Properties.check("IK",
                               Binding(get: { posing.ikOn },
                                       set: { on in if on != posing.ikOn { posing.toggleIK() } }),
                               fallback: false)
              if posing.ikOn
              {
                avar("ik",
                     range: 0 ... 1,
                     step: 0.01)
                avar("pole",
                     range: -180 ... 180,
                     step: 0.5)
              }
            }
          }
        }
      }
    }

    /// The words an animator reads beside each avar's slider.
    private static let titles = [
      "rx": "Rotate X",
      "ry": "Rotate Y",
      "rz": "Rotate Z",
      "tx": "Move X",
      "ty": "Move Y",
      "tz": "Move Z",
      "size": "Size",
      "ik": "IK Blend",
      "pole": "Pole",
    ]

    /// How far a joint avar's slider runs.
    private func range(of channel: String,
                       _ rig: Posing.Rig,
                       _ bone: Int) -> ClosedRange<Double>
    {
      if channel.hasPrefix("r") { return -180 ... 180 }

      return channel == "size" ? 0 ... 4 : reach(rig, bone)
    }

    /// How far a bone's move slider runs. It covers a few of the bone's own lengths in each direction, so a small bone
    /// gets a fine slider.
    private func reach(_ rig: Posing.Rig,
                       _ bone: Int) -> ClosedRange<Double>
    {
      let along = Posing.Pose.row(rig.restJointToParent[bone], 3)
      let length = (along * along).sum().squareRoot()
      let span = max(length * 3, 0.5)
      return -span ... span
    }

    /// A slider for one avar of the picked bone, with its key mark. Both are native views that read the pose as it
    /// changes, so dragging in the viewport or on the slider, and ending the drag, redraws nothing around them.
    private func avar(_ channel: String,
                      range: ClosedRange<Double>,
                      step: Double) -> some View
    {
      let angle = channel.hasPrefix("r") || channel == "pole"
      let title = Self.titles[channel] ?? channel
      let posing = posing
      return Properties.row(title,
                            decorated: LiveKeyMark(read: { posing.keyState(channel) },
                                                   toggle: { posing.toggleKey(channel) }))
      {
        SliderField(value: Binding(get: { posing.values[channel] ?? Posing.rest(channel) },
                                   set: { posing.scrub(channel, $0) }),
                    range: range,
                    step: step,
                    live: true,
                    ended: { posing.endDrag() },
                    name: "avar." + channel,
                    fallback: Posing.rest(channel))
        {
          if angle { return String(format: "%.1f°", $0) }
          if channel == "ik" { return String(format: "%.0f%%", $0 * 100) }

          return String(format: "%.3f", $0)
        }
      }
    }
  }

  /// Shows what the body holds on to while a drag pulls it. The bar over the viewport has whether it pulls the whole
  /// body, whether the feet stay and how stiff it is, which only a touch screen has no room for.
  @MainActor
  struct BodyControls: View
  {
    @State private var posing: PoseSession

    init(posing: PoseSession)
    {
      _posing = State(wrappedValue: posing)
    }

    var body: some View
    {
      PropertiesPanel("Full Body", expanded: false)
      {
        if Lib.FormFactor.isTouch { pull }
        Properties.check("Keep Balance",
                         posing.$hold.balance,
                         fallback: false)
        Properties.check("Joint Limits",
                         posing.$hold.limits,
                         fallback: true)
        Properties.check("Hold Head Level",
                         posing.$hold.head,
                         fallback: true)
        if !posing.hold.pins.isEmpty
        {
          Properties.row("Pins")
          {
            PanelButton("Clear \(posing.hold.pins.count)") { posing.hold.pins = [] }
          }
        }
      }
    }

    private var pull: some View
    {
      Group
      {
        Properties.check("Pull Whole Body",
                         posing.$wholeBody,
                         fallback: true)
        Properties.check("Plant Feet",
                         posing.$hold.feet,
                         fallback: true)
        Properties.slider("Stiffness",
                          posing.$hold.stiffness,
                          in: 0.1 ... 5,
                          step: 0.1,
                          fallback: 1) { String(format: "%.1f", $0) }
        Properties.slider("Ease Over",
                          posing.$easeOver,
                          in: 0 ... 24,
                          step: 1,
                          fallback: 0) { $0 < 0.5 ? "Off" : String(format: "%.0f frames", $0) }
        Properties.slider("Plant For",
                          posing.$plantSpan,
                          in: 2 ... 96,
                          step: 1,
                          fallback: PoseSession.defaultPlantSpan) { String(format: "%.0f frames", $0) }
      }
    }
  }

  /// Shows what the viewport draws around the pose: ghosts, the picked bone's path and the swinging chains.
  @MainActor
  struct DisplayControls: View
  {
    @State private var posing: PoseSession

    init(posing: PoseSession)
    {
      _posing = State(wrappedValue: posing)
    }

    var body: some View
    {
      PropertiesPanel("Display", expanded: false)
      {
        if posing.onion
        {
          Properties.slider("Ghosts",
                            posing.$onionSpan,
                            in: 1 ... 8,
                            step: 1,
                            fallback: PoseSession.defaultOnionSpan) { String(format: "%.0f each way", $0) }
          Properties.slider("Every",
                            posing.$onionStep,
                            in: 1 ... 12,
                            step: 1,
                            fallback: PoseSession.defaultOnionStep) { String(format: "%.0f frames", $0) }
        }
        Properties.slider("Bone Opacity",
                          posing.$boneOpacity,
                          in: 0.05 ... 1,
                          step: 0.05,
                          fallback: 1) { String(format: "%.0f%%", $0 * 100) }
        Properties.slider("Bone Width",
                          posing.$boneWidth,
                          in: 0.25 ... 2,
                          step: 0.05,
                          fallback: 1) { String(format: "%.0f%%", $0 * 100) }
        Properties.row("Bones")
        {
          ColorField(color: posing.$boneColor,
                     fallback: PoseSession.defaultBoneColor)
        }
        Properties.row("Picked")
        {
          ColorField(color: posing.$pickedColor,
                     fallback: PoseSession.defaultPickedColor)
        }
        Properties.row("Under Pointer")
        {
          ColorField(color: posing.$hoverColor,
                     fallback: PoseSession.defaultHoverColor)
        }
        Properties.row("") { PanelButton("Reset Bones") { posing.resetBoneLook() } }
      }
    }
  }

  /// Shows the animation time at the playhead and how fast it runs from there, which can be pinned to slow down, speed
  /// up or hold a stretch.
  @MainActor
  struct RetimeControls: View
  {
    @State private var posing: PoseSession
    @State private var job: RenderJob

    init(posing: PoseSession,
         job: RenderJob)
    {
      _posing = State(wrappedValue: posing)
      _job = State(wrappedValue: job)
    }

    var body: some View
    {
      PropertiesPanel("Timing", expanded: false)
      {
        // The frame shown and the speed change with the playhead, so they are native views that read them as they
        // change, and the panel isn't redrawn on every frame of playback.
        Properties.row("Shows Frame",
                       decorated: LiveKeyMark(read: { [posing] in posing.pinned ? .keyed : posing.retime == nil ? .none : .animated },
                                              toggle: { [posing] in posing.pinned ? posing.unpin() : posing.pin() }))
        {
          SliderField(value: Binding(get: { posing.animationTime },
                                     set: { posing.pin($0) }),
                      range: Double(min(job.frameStart, job.frameEnd)) ... Double(max(job.frameStart, job.frameEnd, job.frameStart + 1)),
                      step: 1,
                      live: true) { String(format: "%.0f", $0) }
        }
        Properties.row("Speed From Here")
        {
          SliderField(value: Binding(get: { posing.speed },
                                     set: { posing.pace($0) }),
                      range: 0 ... 4,
                      step: 0.05,
                      live: true,
                      fallback: 1) { String(format: "%.0f%%", $0 * 100) }
        }
        Properties.row("")
        {
          ControlWidthReader
          { room in
            let share = Double(room - 8) / 3
            HStack(spacing: 4)
            {
              PanelButton("Pin",
                          accent: true,
                          width: share) { posing.pin() }
              PanelButton("Unpin", width: share) { posing.unpin() }
              PanelButton("Clear", width: share) { posing.clearRetime() }
            }
          }
        }
      }
    }
  }

  /// Shows the saved poses as rendered tiles. A click lights a pose, a double click keys it at the playhead using the
  /// blend, and x takes the lit pose out of the library.
  @MainActor
  struct PoseLibrary: View
  {
    @State private var posing: PoseSession
    @State private var thumbnails: PoseThumbnails
    let width: Double
    let name: Binding<String>
    let branch: Binding<Bool>

    /// What a saved pose is named until another name is typed.
    static let standardName = "Pose"

    init(posing: PoseSession,
         thumbnails: PoseThumbnails,
         width: Double,
         name: Binding<String>,
         branch: Binding<Bool>)
    {
      self.width = width
      _posing = State(wrappedValue: posing)
      _thumbnails = State(wrappedValue: thumbnails)
      self.name = name
      self.branch = branch
    }

    var body: some View
    {
      PropertiesPanel("Pose Library")
      {
        if let editing = posing.editingPose
        {
          Properties.row("Editing") { label(editing) }
          Properties.row("")
          {
            HStack(spacing: 4)
            {
              PanelButton("Update Pose",
                          accent: true,
                          width: 86) { posing.updatePose() }
              PanelButton("Done", width: 86) { posing.stopEditingPose() }
            }
          }
        }

        let poses = posing.poses
        let items = poses.map
        { pose in
          ThumbnailItem(key: "pose:" + pose,
                        title: pose,
                        file: thumbnails.urls["pose:" + pose],
                        rendering: thumbnails.pending.contains("pose:" + pose),
                        lit: pose == posing.selectedPose || pose == posing.editingPose)
        }
        ThumbnailGrid(items: items,
                      width: width,
                      picture: { thumbnails.pictures[$0] }) { press(poses[$0]) }
          .onHover { posing.libraryHovered = $0 }

        Properties.row("Blend")
        {
          SliderField(value: posing.$blend,
                      range: 0 ... 1,
                      step: 0.05,
                      name: "blend",
                      fallback: 1) { String(format: "%.0f%%", $0 * 100) }
        }
        Properties.row("Name") { TextLine(text: name, fallback: Self.standardName) }
        Properties.check("Picked Branch Only",
                         branch,
                         fallback: false)
        Properties.row("")
        {
          PanelButton("Save Pose", accent: true)
          {
            posing.savePose(name.wrappedValue,
                            branch: branch.wrappedValue)
          }
        }
      }
    }

    /// A click lights a tile, and a second click on it soon after keys its pose at the playhead.
    private func press(_ pose: String)
    {
      let now = Date()
      if posing.selectedPose == pose, now.timeIntervalSince(PoseLibrary.lastPress) < 0.4
      {
        posing.applyPose(pose)
        PoseLibrary.lastPress = .distantPast
        return
      }

      posing.selectedPose = pose
      PoseLibrary.lastPress = now
    }

    @MainActor private static var lastPress = Date.distantPast

    private func label(_ text: String) -> some View
    {
      Text(text)
        .font(Properties.font)
        .foregroundColor(Properties.text)
    }
  }
}
