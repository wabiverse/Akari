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
import Foundation
import HydraKit
import HydraKitUI
import SwiftCrossUI
#if os(macOS)
  import AppKit
#endif

extension Kraken
{
  /// The window's layout.
  @MainActor
  struct Workspace: View
  {
    static let sidebarDefault = Double(Properties.width + 30)
    /// Areas get as small as a header, so their edges can still be grabbed. Anything that doesn't fit is cut off.
    static let sidebarMinimum = 40.0
    static let timelineMinimum = 0.0
    static let outlinerMinimum = 26.0

    /// The size an area is drawn at, between its minimum and `max`.
    static func shown(_ size: Double,
                      minimum: Double,
                      max: Double) -> Double
    {
      min(Swift.max(size, minimum), max)
    }

    let engine: Akari.RenderEngine
    let hydra: Hydra.RenderEngine
    let driver: any Akari.HydraFrameDriver
    let scene: Binding<Kraken.SceneFile>
    /// Observed so that switching the editor under the viewport swaps the view there. It publishes no per frame
    /// changes.
    @State var timeline: Kraken.Timeline

    @State var settings: Kraken.HUDState
    @State var renderJob: Kraken.RenderJob
    /// Whether the timeline shows in every tab that starts out with it.
    @State var showsSharedTimeline = true
    /// The tabs that start out without the timeline but show it.
    @State var timelineTabs: Set<Kraken.Layout.Tab> = []
    /// The swift session, which lives as long as the window, so switching editors keeps its names.
    @State var console = Kraken.SwiftConsole()
    /// The script of the open stage, which keeps its text while other editors show.
    @State var script = Kraken.ScriptEditor()
    @State var openMenu: TopMenu?
    @State var showsProperties = true
    @State var showsAssets = true
    static let assetsDefault = 200.0
    static let assetsMinimum = 26.0
    @State var showsObjects = true
    static let objectsDefault = 330.0
    static let objectsMinimum = 40.0

    /// Whether the timeline, or the editor in its place, shows in the open tab.
    private var showsTimeline: Bool
    {
      get { layout.tab.hidesTimeline ? timelineTabs.contains(layout.tab) : showsSharedTimeline }
      nonmutating set
      {
        if !layout.tab.hidesTimeline { showsSharedTimeline = newValue }
        else if newValue { timelineTabs.insert(layout.tab) }
        else { timelineTabs.remove(layout.tab) }
      }
    }

    /// The window's content size. Areas are capped to it so they can't push the window past the screen.
    private static var room: (width: Double, height: Double)
    {
      #if os(macOS)
        if let size = (NSApp.keyWindow ?? NSApp.mainWindow)?.contentLayoutRect.size
        {
          return (Double(size.width), Double(size.height))
        }
      #endif
      return (1600, 1000)
    }

    /// The narrowest the middle column gets beside the side areas, the same small minimum every area has. Its view
    /// still fits that width, and its header runs past the edge and scrolls.
    static let middleMinimum = sidebarMinimum

    /// Leaves the middle column its minimum width.
    private static var sidebarMaximum: Double
    {
      max(room.width - middleMinimum, sidebarMinimum)
    }

    /// Leaves the viewport a header tall, plus the bars around it.
    private static var timelineMaximum: Double
    {
      max(room.height - 156, timelineMinimum)
    }

    /// The widest a side area can get next to an area `beside` wide on the other side.
    private static func sideMaximum(beside: Double) -> Double
    {
      max(sidebarMaximum - beside, sidebarMinimum)
    }

    /// The tallest an area under the viewport can get above or below an area `beside` tall.
    private static func bottomMaximum(beside: Double) -> Double
    {
      max(timelineMaximum - beside, timelineMinimum)
    }

    /// The height an editor under the viewport needs to be useful.
    private static func room(for editor: Timeline.Editor) -> Double
    {
      switch editor
      {
        case .ruler:
          Double(TimelineView.rulerHeight)
        case .dopeSheet:
          #if os(macOS)
            Double(DopeSheetView.height)
          #else
            220
          #endif
        case .splines:
          #if os(macOS)
            Double(SplineEditorView.height)
          #else
            300
          #endif
        case .sequence:
          #if os(macOS)
            Double(SequenceTracksView.height)
          #else
            Double(TimelineView.rulerHeight)
          #endif
        case .console:
          230
        case .script:
          320
      }
    }

    /// Grows the area under the viewport when the editor switched to needs more room.
    private func editorChanged(_ editor: Timeline.Editor)
    {
      let room = Self.room(for: editor)
      if areas.timelineBody < room { areas.timelineBody = room }
    }

    /// Shows an editor under the viewport, or hides the area when that editor is already showing.
    private func toggle(_ editor: Timeline.Editor)
    {
      if showsTimeline, layout.areaKind(in: .bottom) == Kraken.AreaKind(editor)
      {
        showsTimeline = false
        return
      }

      reveal(editor)
    }

    /// Shows an editor under the viewport with room for it, even when it is already showing.
    private func reveal(_ editor: Timeline.Editor)
    {
      pick(Kraken.AreaKind(editor), in: .bottom)
    }

    /// Shows an editor in place of the timeline, or gives the timeline back when that editor still shows.
    private func lend(_ editor: Timeline.Editor?)
    {
      let shown = layout.areaKind(in: .bottom)
      guard let editor
      else
      {
        guard let lent = timeline.lent else { return }

        timeline.lent = nil
        guard shown == Kraken.AreaKind(lent.editor) else { return }

        layout.setAreaKind(.timeline, in: .bottom)
        if areas.timelineBody == lent.after { areas.timelineBody = lent.before }
        return
      }
      guard shown == .timeline, layout.isShown(.bottom) else { return }

      let before = areas.timelineBody
      reveal(editor)
      timeline.lent = (editor, before, areas.timelineBody)
    }

    /// Shows an editor in an area. The bottom area opens with room for it.
    private func pick(_ kind: Kraken.AreaKind,
                      in slot: Kraken.AreaSlot)
    {
      layout.setAreaKind(kind, in: slot)
      guard slot == .bottom else { return }

      showsTimeline = true
      if let editor = kind.editor { editorChanged(editor) }
      else
      {
        // nodes need more room than a list does
        let room = kind == .nodes ? 360 : Self.room(for: .console)
        if areas.timelineBody < room { areas.timelineBody = room }
      }
    }

    /// The width of the area left of the viewport, or 0 when there is none.
    private var leftWidth: Double
    {
      guard layout.isShown(.left), layout.isShown(.center) else { return 0 }

      return Self.shown(areas.objectsWidth,
                        minimum: Self.objectsMinimum,
                        max: Self.sidebarMaximum)
    }

    /// The width of the sidebar, or 0 when it is hidden.
    private var rightWidth: Double
    {
      layout.isShown(.top) || layout.isShown(.side) ? Self.sidebarShown(areas) : 0
    }

    /// The height of the assets under the viewport, or 0 when they are hidden.
    private var assetsShown: Double
    {
      layout.isShown(.shelf)
        ? Self.shown(areas.assetsHeight,
                     minimum: Self.assetsMinimum,
                     max: Self.timelineMaximum)
        : 0
    }

    /// The height of the area under the viewport with its header, or 0 when it is hidden.
    private var bottomShown: Double
    {
      layout.isShown(.bottom) ? Self.timelineShown(areas) + Double(TimelineView.headerHeight) : 0
    }

    /// The editor an area shows, at the width the area has. A nil `height` fills the room the area is given.
    @ViewBuilder
    private func areaContent(_ slot: Kraken.AreaSlot,
                             width: Double,
                             height: Double?) -> some View
    {
      let kind = layout.areaKind(in: slot)
      let below = height.map { max($0 - Kraken.AreaHeader.height, 0) }
      let rows = height.map { max($0 - Double(TimelineView.headerHeight), 0) }
      switch kind
      {
        case .viewport:
          Kraken.ExtraViewportView(layout: layout, slot: slot)
        case .assets:
          AssetBrowser(layout: layout,
                       shelf: slot.isTall
                         && layout.tab != .shading ? AssetShelf.objects : AssetShelf.materials,
                       slot: slot)
        case .files:
          FileArea(layout: layout,
                   slot: slot,
                   height: below)
        case .timeline,
             .dopeSheet,
             .graph,
             .sequence:
          TimelineView(timeline: timeline,
                       job: renderJob,
                       layout: layout,
                       bodyHeight: rows,
                       slot: slot,
                       shown: slot == .bottom ? nil : kind.editor)
        case .image,
             .uvs:
          ImageEditor(layout: layout,
                      slot: slot,
                      height: below,
                      showsUVs: kind == .uvs)
        case .nodes:
          NodeEditor(layout: layout,
                     slot: slot,
                     height: below)
        case .console:
          SwiftConsoleView(console: console,
                           timeline: timeline,
                           layout: layout,
                           bodyHeight: rows,
                           slot: slot)
        case .script:
          ScriptEditorView(script: script,
                           timeline: timeline,
                           layout: layout,
                           bodyHeight: rows,
                           slot: slot)
        case .animation:
          VStack(spacing: 0)
          {
            AreaHeader(layout: layout, slot: slot)
            if (below ?? 1) > 0
            {
              AnimationBrowser(layout: layout,
                               job: renderJob,
                               width: width)
                .frame(height: below)
            }
          }
        case .info:
          VStack(spacing: 0)
          {
            AreaHeader(layout: layout, slot: slot)
            #if os(macOS)
              if (below ?? 1) > 0
              {
                NativeView(make: { InfoLogView() })
                  .frame(height: below)
              }
            #endif
          }
        case .outliner:
          PrimOutliner(layout: layout, slot: slot)
        case .properties:
          Strip(.vertical,
                alignment: .leading,
                fill: 1)
          {
            AreaHeader(layout: layout, slot: slot)
            if layout.tab == .sculpting
            {
              SculptProperties(layout: layout, width: max(Int(width) - 30, 0))
            }
            else
            {
              HUD(state: settings,
                  job: renderJob,
                  inspector: layout.inspector,
                  width: max(Int(width) - 30, 0))
            }
          }
        case .preferences:
          VStack(spacing: 0)
          {
            AreaHeader(layout: layout, slot: slot)
            if (below ?? 1) > 0
            {
              PreferencesView()
                .frame(height: below)
            }
          }
      }
    }

    /// Leaves the properties panel a header tall.
    private static var outlinerMaximum: Double
    {
      max(room.height - 96, outlinerMinimum)
    }

    /// The area sizes that the edges drag. The workspace itself never watches them.
    private var areas: Kraken.AreaSizes
    {
      layout.areas
    }

    private static func timelineShown(_ areas: Kraken.AreaSizes) -> Double
    {
      shown(areas.timelineBody,
            minimum: timelineMinimum,
            max: timelineMaximum)
    }

    private static func sidebarShown(_ areas: Kraken.AreaSizes) -> Double
    {
      shown(areas.sidebarWidth,
            minimum: sidebarMinimum,
            max: sidebarMaximum)
    }

    private static func outlinerShown(_ areas: Kraken.AreaSizes) -> Double
    {
      shown(areas.outlinerHeight,
            minimum: outlinerMinimum,
            max: outlinerMaximum)
    }

    @State var showsStatistics = true
    @State var showsAbout = false
    /// The preferences shown over the workspace, where the platform has only the one window.
    @State var showsPreferences = false
    @Environment(\.openWindow) var openWindow
    @State var layout: Kraken.Layout
    /// The panel the touch layout shows under or beside the viewport, or none for the viewport alone.
    @State var panel: Kraken.TouchPanel?

    init(engine: Akari.RenderEngine,
         hydra: Hydra.RenderEngine,
         driver: any Akari.HydraFrameDriver,
         settings: Kraken.HUDState,
         layout: Kraken.Layout,
         renderJob: Kraken.RenderJob,
         timeline: Kraken.Timeline,
         scene: Binding<Kraken.SceneFile>)
    {
      self.engine = engine
      self.hydra = hydra
      self.driver = driver
      self.scene = scene
      _settings = State(wrappedValue: settings)
      _renderJob = State(wrappedValue: renderJob)
      _timeline = State(wrappedValue: timeline)
      layout.sceneURL = scene.wrappedValue.fileURL
      if let url = scene.wrappedValue.fileURL { Kraken.RecentScenes.note(url) }
      let playback = timeline.playback
      layout.adoptStage =
      { url, probeTimes in
        scene.wrappedValue = Kraken.SceneFile(fileURL: url)
        renderJob.path = Kraken.RenderJob.defaultOutputPath(for: url)
        renderJob.adoptStage()
        hydra.performOnFrameQueue { playback.adoptStage() }
        Task { @MainActor in await playback.prebakeProbes(at: probeTimes) }
      }

      layout.toggleCamera = { [renderJob] in renderJob.toggleCameraView() }
      layout.looksThroughCamera = { [renderJob] in renderJob.lookingThrough }

      // The save writes the frame range and rate, so changing them leaves the scene with unsaved changes.
      layout.timelineToSave = { [renderJob] in renderJob.timelineToSave }
      layout.adoptTimeCodes = { [renderJob] in renderJob.adoptTimeCodes($0) }
      renderJob.onTimelineEdit =
      { [weak layout] text in
        layout?.edited = true
        Kraken.MessageBus.shared.post(.timeline, text)
      }

      layout.keyframes.timeline = timeline
      timeline.onFrame = { [weak layout] playing in layout?.keyframes.frameChanged(playing: playing) }
      _layout = State(wrappedValue: layout)
    }

    var body: some View
    {
      if Lib.FormFactor.isTouch { followingScenes(touchBody) } else { followingScenes(desktopBody) }
    }

    /// Starts a render asked for at launch, and opens scenes handed to the app.
    private func followingScenes(_ content: some View) -> some View
    {
      content
        .overlay { preferencesLayer }
        .onAppear
        {
          renderJob.startPendingJob()
          startSculptingIfAsked()
          layout.refreshLayers()
          if layout.sceneURL == nil { layout.select([Lib.StageManager.startingCube]) }
          layout.showPreferences = { openPreferences() }
          timeline.reveal = { editor in if !layout.shows(Kraken.AreaKind(editor)) { reveal(editor) } }
          timeline.lend = { editor in lend(editor) }
          layout.pickArea = { kind, slot in pick(kind, in: slot) }
          layout.openScript =
          { [script] file in
            script.open(file)
            if !layout.shows(.script) { pick(.script, in: .bottom) }
          }
          #if os(macOS)
            AreaKindMenu.listen(layout)
            AreaCorners.listen(layout)
            HeldDrawables.listen(layout)

            // shows the splash screen once the window is up when kraken launches without a scene
            if !Lib.FormFactor.isTouch, layout.sceneURL == nil
            {
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.4)
              {
                MainActor.assumeIsolated { Kraken.Splash.showAtLaunch(layout) }
              }
            }
          #endif
        }
        .onOpenURL
        { url in
          guard url.isFileURL else { return }

          // Leaves the open event and comes to the front first. A save prompt behind the Finder used to block every
          // later open.
          DispatchQueue.main.async
          {
            #if os(macOS)
              NSApp.activate()
              NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
              Kraken.Splash.dismiss()
            #endif

            // A file that isn't usd imports into the open scene the way a drop from the Finder does.
            if Kraken.FileFormat(of: url) != nil
            {
              layout.importMesh(url)
              return
            }

            // A scene from the Files app needs its folder too, or its references stay out of reach.
            Kraken.Lib.Dialogs.openHanded(url) { layout.replaceStage(with: $0, asking: true) }
          }
        }
    }

    /// Opens the sculpting tab once, in the look the launch asked for.
    private func startSculptingIfAsked()
    {
      let args = Kraken.parseArgs()
      guard args.sculptShading != nil, layout.tab != .sculpting else { return }

      layout.open(.sculpting)
      if let look = args.sculptShading.flatMap({ name in Kraken.SculptShading.allCases.first { $0.rawValue.lowercased() == name.lowercased() } })
      {
        layout.sculpt.shading = look
      }
    }

    /// The hydra viewport with the passepartout and the tools drawn over it, shared by both layouts.
    var viewportCanvas: some View
    {
      Hydra.Viewport(layout.viewportRenderer)
        .frame(minWidth: Lib.FormFactor.isTouch ? 160 : 40, minHeight: Lib.FormFactor.isTouch ? 160 : 26)
        .overlay
        {
          // A game shows only what it plays, so the camera's frame stays out of the game tab and every running game.
          if renderJob.showsPassepartout, !layout.playsGame, layout.tab != .game
          {
            Passepartout(aspect: renderJob.aspect, over: renderJob.cameraView)
          }
        }
        .overlay { layoutOverlay }
    }

    /// The desktop layout, with menus along the top, the viewport and timeline, and the outliner and properties beside
    /// them.
    private var desktopBody: some View
    {
      // A game filling the screen keeps only its viewport, and every bar and panel steps aside.
      let fills = layout.gameFillsScreen

      // Joining an area into the timeline, the assets or the object list's neighbour hides it, the same as its
      // toggle does.
      let tab = layout.tab
      let hasLeft = tab == .assets || tab == .shading
      layout.hidesArea =
      { [assets = $showsAssets, objects = $showsObjects] slot in
        switch slot
        {
          case .bottom: showsTimeline = false
          case .shelf where tab == .assets: assets.wrappedValue = false
          case .left where hasLeft: objects.wrappedValue = false
          default: return false
        }
        return true
      }
      layout.showsArea =
      { [timeline = showsTimeline, assets = showsAssets, objects = showsObjects, properties = showsProperties] slot in
        switch slot
        {
          case .left: hasLeft && objects
          case .shelf: tab == .assets && assets
          case .bottom: timeline
          case .top,
               .side: properties
          default: true
        }
      }

      return VStack(spacing: 0)
      {
        if !fills
        {
          topBar
          Rectangle()
            .fill(TopMenu.bar)
            .frame(height: 1)
        }
        Group
        {
          if let slot = layout.maximized, !fills
          {
            maximizedArea(slot)
          }
          else
          {
            areaRow(fills: fills)
          }
        }
        .padding(fills ? 0 : 3)
        .background(TopMenu.bar)
        .overlay(alignment: .topLeading) { menuLayer }
        .overlay { aboutLayer }
        if !fills
        {
          StatusBar(layout: layout)
        }
      }
    }

    /// The areas side by side, sized by their edges. The middle column and the sidebar each fill the window when
    /// joins took in every area of the other, and a game filling the screen keeps only its viewport.
    @ViewBuilder
    private func areaRow(fills: Bool) -> some View
    {
      let column = [
        Kraken.AreaSlot.left,
        .center,
        .shelf,
        .bottom,
      ].contains(where: layout.isShown)
      let sidebar = layout.isShown(.top) || layout.isShown(.side)
      if fills
      {
        viewportArea(fills: true, slot: layout.mainViewportArea ?? .center)
      }
      else
      {
        HStack(spacing: 0)
        {
          // The middle column takes whatever width the sidebar leaves, and never asks for more. Its editors have bars
          // of fixed width, like the timeline's transport buttons, and a column sized from them would push the window
          // past the edge of the screen as the sidebar grows. A host takes exactly the width it is given.
          if column
          {
            AreaHost { room in middleColumn(width: room.width) }
          }

          if sidebar, column
          {
            AreaSized(areas, watching: areas.sidebar)
            { sizes in
              HStack(spacing: 0)
              {
                AreaEdge(axis: .vertical,
                         sizes: sizes,
                         shown: { Self.sidebarShown(sizes) },
                         shownBelow: true)
                { dx in
                  let most = Self.sideMaximum(beside: leftWidth)
                  sizes.sidebarWidth = min(max(sizes.sidebarWidth - dx, Self.sidebarMinimum), most)
                }
                reset: {
                  sizes.sidebarWidth = Self.sidebarDefault
                  sizes.outlinerHeight = PrimOutliner.height
                }
                sidebarColumn(width: Self.sidebarShown(sizes), sizes: sizes)
              }
            }
          }
          else if sidebar
          {
            AreaHost { room in sidebarColumn(width: room.width, sizes: areas) }
          }
        }
      }
    }

    /// The outliner area above the properties area, `width` wide. Either one fills the sidebar when a join took in
    /// the other.
    @ViewBuilder
    private func sidebarColumn(width: Double,
                               sizes: Kraken.AreaSizes) -> some View
    {
      let top = layout.isShown(.top)
      let side = layout.isShown(.side)
      VStack(alignment: .leading, spacing: 0)
      {
        if top, side
        {
          let outliner = Self.outlinerShown(sizes)
          areaTree(.top, fills: false)
            .frame(width: width, height: outliner)
            .area("outliner", "sidebar")
          AreaEdge(axis: .horizontal,
                   sizes: sizes,
                   shown: { Self.outlinerShown(sizes) })
          { dy in
            sizes.outlinerHeight = min(max(sizes.outlinerHeight + dy, Self.outlinerMinimum), Self.outlinerMaximum)
          }
          reset: { sizes.outlinerHeight = PrimOutliner.height }
          .frame(width: width)
          areaTree(.side, fills: true)
            .frame(width: width, alignment: .leading)
            .area("sidebar", "properties")
        }
        else if top
        {
          filling(.top, "outliner", "sidebar")
        }
        else if side
        {
          filling(.side, "sidebar", "properties")
        }
      }
    }

    /// The viewport with the areas beside and under it. The areas under the viewport are held to the column's `width`,
    /// so a bar wider than the column is cut off at the area's edge rather than widening the window. Whichever areas
    /// joins left fill the column: the area beside the middle takes the middle's place, and the areas under it take
    /// the whole column when the areas above them are gone.
    private func middleColumn(width: Double) -> some View
    {
      let left = layout.isShown(.left)
      let center = layout.isShown(.center)
      let shelf = layout.isShown(.shelf)
      let bottom = layout.isShown(.bottom)
      let upper = left || center
      return VStack(spacing: 0)
      {
        if upper
        {
          HStack(spacing: 0)
          {
            if left, center
            {
              leftArea()
            }
            else if left
            {
              filling(.left, "objects")
            }
            if center
            {
              // The editor in the middle takes the width that the area and edge on its left leave.
              areaTree(.center, fills: true)
            }
          }
        }
        if shelf, upper
        {
          AreaSized(areas, watching: areas.assets)
          { sizes in
            VStack(spacing: 0)
            {
              AreaEdge(axis: .horizontal,
                       sizes: sizes,
                       shown: {
                         Self.shown(sizes.assetsHeight,
                                    minimum: Self.assetsMinimum,
                                    max: Self.timelineMaximum)
                       },
                       shownBelow: true)
              { dy in
                let most = Self.bottomMaximum(beside: bottomShown)
                sizes.assetsHeight = min(max(sizes.assetsHeight - dy, Self.assetsMinimum), most)
              }
              reset: { sizes.assetsHeight = Self.assetsDefault }
              let shown = Self.shown(sizes.assetsHeight,
                                     minimum: Self.assetsMinimum,
                                     max: Self.timelineMaximum)
              areaTree(.shelf, fills: false)
                .frame(width: width,
                       height: shown,
                       alignment: .topLeading)
                .area("assets")
            }
          }
        }
        else if shelf
        {
          // With nothing above it, the assets area takes the room that the area under it leaves.
          filling(.shelf, "assets")
        }
        if bottom, upper || shelf
        {
          AreaSized(areas, watching: areas.timeline)
          { sizes in
            VStack(spacing: 0)
            {
              AreaEdge(axis: .horizontal,
                       sizes: sizes,
                       shown: { Self.timelineShown(sizes) },
                       shownBelow: true)
              { dy in
                let most = Self.bottomMaximum(beside: assetsShown) - Double(TimelineView.headerHeight)
                sizes.timelineBody = min(max(sizes.timelineBody - dy, Self.timelineMinimum), max(most, 0))
              }
              reset: { sizes.timelineBody = Self.room(for: layout.areaKind(in: .bottom).editor ?? .console) }
              let height = Self.timelineShown(sizes) + Double(TimelineView.headerHeight)
              areaTree(.bottom, fills: false)
                .frame(width: width,
                       height: height,
                       alignment: .topLeading)
                .area("timeline")
            }
          }
        }
        else if bottom
        {
          filling(.bottom, "timeline")
        }
      }
    }

    /// A workspace area that takes all the room it is given, because joins took in the areas beside it. `name` and
    /// `other` are the names the pointer finds it by.
    private func filling(_ base: Kraken.AreaSlot,
                         _ name: String,
                         _ other: String? = nil) -> some View
    {
      areaTree(base, fills: false)
        .area(name, other ?? name)
    }

    /// The object assets left of the middle in the assets tab, at the width their edge drags.
    private func leftArea() -> some View
    {
      AreaSized(areas, watching: areas.objects)
      { sizes in
        HStack(spacing: 0)
        {
          let shown = Self.shown(sizes.objectsWidth,
                                 minimum: Self.objectsMinimum,
                                 max: Self.sidebarMaximum)
          areaTree(.left, fills: true)
            .frame(width: shown)
            .area("objects")
          AreaEdge(axis: .vertical,
                   sizes: sizes,
                   shown: {
                     Self.shown(sizes.objectsWidth,
                                minimum: Self.objectsMinimum,
                                max: Self.sidebarMaximum)
                   })
          { dx in
            let most = Self.sideMaximum(beside: rightWidth)
            sizes.objectsWidth = min(max(sizes.objectsWidth + dx, Self.objectsMinimum), most)
          }
          reset: { sizes.objectsWidth = Self.objectsDefault }
        }
      }
    }

    /// One area filling the window, with the others hidden.
    @ViewBuilder
    private func maximizedArea(_ slot: Kraken.AreaSlot) -> some View
    {
      if slot.isMade || slot == .center
      {
        leaf(slot,
             width: Self.room.width - 6,
             height: nil)
      }
      else
      {
        areaTree(slot, fills: true)
          .area(slot.names[0])
      }
    }

    /// A workspace area, or the areas that splitting it made, laid out across the room it is given. An area that
    /// `fills` leaves its editor to take the height by itself.
    private func areaTree(_ base: Kraken.AreaSlot,
                          fills: Bool) -> some View
    {
      let layout = layout
      return AreaHost
      { room in
        // the tree is read here so that dragging a split only lays out this area
        let tree = layout.areaTree(in: base)
        if tree == .leaf(base)
        {
          leaf(base,
               width: room.width,
               height: fills ? nil : room.height)
        }
        else
        {
          areaNode(tree,
                   in: base,
                   path: [],
                   width: room.width,
                   height: room.height)
        }
      }
    }

    /// One area's editor. The area that holds the main viewport shows it, which is the middle area unless a join
    /// took the middle in or it shows something else, and any other area shows its editor, which is an extra
    /// viewport for a viewport.
    @ViewBuilder
    private func leaf(_ slot: Kraken.AreaSlot,
                      width: Double,
                      height: Double?) -> some View
    {
      if slot == layout.mainViewportArea
      {
        viewportArea(fills: false, slot: slot)
      }
      else if slot == .center
      {
        areaContent(.center,
                    width: width,
                    height: height)
          .frame(width: width, alignment: .topLeading)
          .area("viewport")
      }
      else
      {
        areaContent(slot,
                    width: width,
                    height: height)
      }
    }

    /// The areas of a split tree, each laid out at its share of `width` and `height`, with an edge between the two
    /// halves of every split that drags their share. `path` is where `node` sits in the tree of `base`.
    private func areaNode(_ node: Kraken.AreaNode,
                          in base: Kraken.AreaSlot,
                          path: [Bool],
                          width: Double,
                          height: Double) -> AnyView
    {
      switch node
      {
        case let .leaf(slot):
          return AnyView(AreaHost
          { room in
            leaf(slot,
                 width: room.width,
                 height: room.height)
          }
          .frame(width: width,
                 height: height,
                 alignment: .topLeading)
          .area(slot.isMade ? slot.names[0] : "area." + slot.rawValue))

        case let .split(sideBySide,
                        fraction,
                        first,
                        second):
          let length = sideBySide ? width : height
          let room = length.isFinite ? max(length - AreaEdge.thickness, 0) : 0
          let a = fraction.isFinite ? (room * fraction).rounded() : (room / 2).rounded()
          let b = max(room - a, 0)
          let layout = layout
          let edge = AreaEdge(axis: sideBySide ? .vertical : .horizontal)
          { delta in
            // The share is read again on every move, so moves that come before the next layout all count.
            guard room > 0 else { return }

            let now = layout.splitFraction(in: base, at: path)
            layout.dragSplit(in: base,
                             at: path,
                             to: (room * now + delta) / room)
          }
          reset: { layout.resizeSplit(in: base, at: path, to: 0.5) }
          ended: { layout.endSplitDrag(cancelled: $0) }

          if sideBySide
          {
            return AnyView(HStack(spacing: 0)
            {
              areaNode(first,
                       in: base,
                       path: path + [false],
                       width: a,
                       height: height)
              edge
              areaNode(second,
                       in: base,
                       path: path + [true],
                       width: b,
                       height: height)
            })
          }
          return AnyView(VStack(spacing: 0)
          {
            areaNode(first,
                     in: base,
                     path: path + [false],
                     width: width,
                     height: a)
            edge
            areaNode(second,
                     in: base,
                     path: path + [true],
                     width: width,
                     height: b)
          })
      }
    }

    /// The main viewport with its header and tools, in the area `slot`.
    private func viewportArea(fills: Bool,
                              slot: Kraken.AreaSlot) -> some View
    {
      Strip(.vertical, fill: 1)
      {
        if !fills
        {
          LayoutHeader(layout: layout, slot: slot)
          if layout.tab == .sculpting
          {
            Rectangle()
              .fill(Color(srgbWhite: 0.09))
              .frame(height: 1)
            SculptHeader(sculpt: layout.sculpt)
          }
          else if layout.tab == .animation
          {
            PoseHeader(posing: layout.posing)
          }
          else if layout.tab == .grooming
          {
            GroomHeader(groom: layout.groom)
          }
          else if layout.tab == .painting
          {
            PaintHeader(painting: layout.painting)
          }
          else if layout.mode == .edit
          {
            EditHeader(layout: layout)
          }

          Rectangle()
            .fill(Color(srgbWhite: 0.09))
            .frame(height: 1)
        }
        // The canvas takes exactly the room the area gives it. Each overlay is cut at the canvas's
        // edges rather than widening it, so a narrow area keeps its whole view and every button
        // stays pinned to its own corner.
        GeometryReader
        { proxy in
          let room = proxy.size
          viewportCanvas
            .frame(width: room.width, height: room.height)
            .overlay(within: room, alignment: .topLeading)
            {
              if showsStatistics, layout.tab != .sculpting { ViewportOverlay(driver: driver) }
            }
            .overlay(within: room, alignment: .topLeading)
            {
              if layout.tab != .sculpting, !layout.playsGame
              {
                LayoutToolbar(layout: layout,
                              room: room.height)
              }
            }
            .overlay(within: room, alignment: .bottomLeading)
            {
              if layout.tab != .sculpting, !layout.playsGame { AdjustBevel(layout: layout) }
            }
            .overlay(within: room, alignment: .topTrailing)
            {
              if layout.tab != .sculpting, !layout.playsGame { headerOptions.padding(8) }
            }
            .overlay(within: room, alignment: .top)
            {
              if layout.tab == .game { GameBar(game: layout.game, settings: settings) }
            }
            .overlay(within: room, alignment: .center)
            {
              if renderJob.showsResult { RenderResult(job: renderJob) }
            }
            .overlay(within: room, alignment: .center)
            {
              // The sculpt viewport lies over the scene's viewport, which pauses while it shows.
              if layout.tab == .sculpting
              {
                let sculpt = layout.sculpt
                SculptCanvas(sculpt: sculpt)
                  .overlay(alignment: .topLeading) { SculptInfo(layout: layout) }
                  .overlay(alignment: .topLeading) { SculptToolShelf(layout: layout) }
                  .overlay(alignment: .topTrailing) { SculptAxes(sculpt: sculpt) }
              }
            }
        }
        if layout.tab == .sculpting
        {
          SculptShelf(sculpt: layout.sculpt)
        }
        else if layout.tab == .grooming
        {
          GroomShelf(groom: layout.groom)
        }
      }
      .area(slot == .center ? "viewport" : "main." + slot.rawValue)
    }

    private var topBar: some View
    {
      HStack(spacing: TopMenu.spacing)
      {
        if let logo = Self.logo
        {
          // Let the bar show through to draw the orca light gray.
          #if os(macOS)
            NativeView(make: {
                         let view = NSImageView(image: NSImage(contentsOf: logo) ?? NSImage())
                         view.imageScaling = .scaleProportionallyUpOrDown
                         view.alphaValue = 0.85
                         return view
                       },
                       size: { _ in ViewSize(12, 18) })
              .frame(width: Double(TopMenu.logoWidth), height: Double(26))
          #else
            Image(logo)
              .resizable()
              .frame(width: 12, height: 18)
              .frame(width: Double(TopMenu.logoWidth), height: Double(26))
          #endif
        }

        ForEach(TopMenu.allCases, id: \.self)
        { menu in
          MenuTitle(title: menu.rawValue,
                    width: menu.width,
                    open: openMenu == menu)
          {
            openMenu = openMenu == menu ? nil : menu
          }
        }

        // A hairline sets the menus apart from the workspace tabs.
        Rectangle()
          .fill(Color(srgbWhite: 1, opacity: 0.12))
          .frame(width: 1, height: 14)
          .padding(.horizontal, 6)
        ForEach(Kraken.Layout.Tab.allCases, id: \.self)
        { tab in
          WorkspaceTab(title: tab.rawValue, selected: layout.tab == tab) { layout.open(tab) }
        }

        Spacer()
        HStack(spacing: 1)
        {
          HeaderMenu(scene.wrappedValue.name,
                     symbol: "cone",
                     width: 150) { recentScenes }
            .tip("Scene", "The open scene, and the ones opened lately")
          ReloadButton(reload:
            {
              let layout = layout
              renderJob.reloadStage { _ in DispatchQueue.main.async { layout.posing.reload() } }
            },
            status: { renderJob.reloadStatus })
        }
        HeaderMenu(layout.departmentName.isEmpty ? "Layer" : layout.departmentName,
                   symbol: "square.3.layers.3d",
                   width: 130) { layerEntries }
          .tip("Layer", "The layer that edits go into")
      }
      .padding(.horizontal, TopMenu.barPadding)
      // In a narrow window the bar keeps its menus and tabs in place, fades out at the edges and scrolls sideways.
      .headerRow(height: 28, scroll: Self.topBarScroll)
      .background(TopMenu.bar)
    }

    private var recentScenes: [MenuEntry]
    {
      let layout = layout
      let open = scene.wrappedValue.fileURL?.standardizedFileURL
      let recent = Kraken.RecentScenes.urls.map
      { url in
        MenuEntry(title: url.lastPathComponent, checked: url.standardizedFileURL == open)
        {
          layout.replaceStage(with: url, asking: true)
        }
      }
      return recent.isEmpty ? [MenuEntry.header("No Recent Scenes")] : [MenuEntry.header("Recent Scenes")] + recent
    }

    private var layerEntries: [MenuEntry]
    {
      layout.refreshLayers()
      return layout.viewport?.entries(.layer) ?? []
    }

    /// How far the top bar is scrolled, so a menu opens under its title wherever the bar has scrolled to.
    private static let topBarScroll = Kraken.HeaderScroll()

    @ViewBuilder
    private var menuLayer: some View
    {
      if let menu = openMenu
      {
        ZStack(alignment: .topLeading)
        {
          Rectangle()
            .fill(Color.clear)
            .onTapGesture { openMenu = nil }
          MenuList(entries: entries(for: menu)) { openMenu = nil }
            .padding(.leading, max(menu.x - Int(Self.topBarScroll.offset), 0))
        }
      }
    }

    /// The options that are open under a button of the viewport's header.
    @ViewBuilder
    private var headerOptions: some View
    {
      if layout.showsOverlayOptions
      {
        OverlayOptions(layout: layout,
                       engine: engine,
                       hydra: hydra) { layout.showsOverlayOptions = false }
      }
      else if layout.showsGizmoOptions
      {
        GizmoOptions(layout: layout) { layout.showsGizmoOptions = false }
      }
      else if layout.showsShadingOptions, layout.shading == .materialPreview
      {
        ShadingOptions(layout: layout) { layout.showsShadingOptions = false }
      }
    }

    private var layoutOverlay: some View
    {
      LayoutOverlay(layout: layout,
                    isPicking: { [settings, layout] in settings.pickingFocus || layout.posing.pickingChain || layout.cloth.picking },
                    isMenuOpen: { openMenu != nil },
                    closeMenu: { openMenu = nil },
                    toggleCamera: { [renderJob] in renderJob.toggleCameraView() },
                    isLookingThrough: { [renderJob] in renderJob.lookingThrough })
    }

    @ViewBuilder
    var aboutLayer: some View
    {
      if showsAbout
      {
        ZStack
        {
          Rectangle()
            .fill(Color(srgbWhite: 0, opacity: 0.35))
            .onTapGesture { showsAbout = false }
          VStack(spacing: 6)
          {
            if let logo = Self.logo
            {
              Image(logo)
                .resizable()
                .frame(width: 32, height: 48)
            }

            Text("Kraken ∙ Akari 灯り")
              .font(.system(size: 14, weight: .semibold))
              .foregroundColor(Properties.text)
            Text("v\(Akari.version)")
              .font(Properties.font)
              .foregroundColor(Properties.label)
            Text("© 2026 Wabi Foundation")
              .font(.system(size: 10))
              .foregroundColor(Color(srgbWhite: 0.55))
          }
          .padding(24)
          .background(RoundedRectangle(cornerRadius: 6).fill(Properties.panel))
          .onTapGesture { showsAbout = false }
        }
      }
    }

    /// Opens the preferences window, or shows the preferences over the workspace where there is only the one window.
    func openPreferences()
    {
      #if canImport(UIKit)
        showsPreferences = true
      #elseif os(Android)
        showsPreferences = true
      #else
        openWindow(id: PreferencesView.windowID)
      #endif
    }

    @ViewBuilder
    var preferencesLayer: some View
    {
      if showsPreferences
      {
        ZStack
        {
          Rectangle()
            .fill(Color(srgbWhite: 0, opacity: 0.35))
            .onTapGesture { showsPreferences = false }
          PreferencesView()
            .frame(width: Double(PreferencesView.defaultWidth),
                   height: Double(PreferencesView.defaultHeight))
            .cornerRadius(6)
        }
      }
    }

    /// The view menu entries that pick what shows under the viewport. The swift console is only listed where it can
    /// run.
    private var editorEntries: [MenuEntry]
    {
      let bottom = layout.areaKind(in: .bottom)
      let plays = bottom.editor != nil
        && bottom != .console
        && bottom != .script
      let timelineEntry = MenuEntry(title: "Timeline", checked: showsTimeline && plays)
      {
        toggle(plays ? timeline.editor : .ruler)
      }
      let consoleEntry = MenuEntry(title: "Swift Console",
                                   checked: showsTimeline && bottom == .console)
      {
        toggle(.console)
      }
      let scriptEntry = MenuEntry(title: "Script Editor",
                                  checked: showsTimeline && bottom == .script)
      {
        toggle(.script)
      }
      return SwiftConsole.isAvailable ? [
        timelineEntry,
        consoleEntry,
        scriptEntry,
      ] : [
        timelineEntry,
      ]
    }

    func entries(for menu: TopMenu) -> [MenuEntry]
    {
      switch menu
      {
        case .file:
          let layout = layout
          var entries = [
            MenuEntry(title: "New", shortcut: "⌘N") { layout.newScene() },
            MenuEntry(title: "Open…", shortcut: "⌘O") { layout.openScene() },
            MenuEntry.separator,
            MenuEntry.submenu("Import",
                              Kraken.FileFormat.allCases.map
                              { format in
                                MenuEntry(title: format.label + "…") { layout.askImport(format) }
                              }),
            MenuEntry.separator,
            MenuEntry(title: "Save", shortcut: "⌘S") { layout.save() },
          ]
          #if os(macOS)
            entries.append(MenuEntry(title: "Save As…", shortcut: "⇧⌘S") { layout.askSaveAs() })
            entries.append(MenuEntry.separator)
            entries.append(MenuEntry(title: "Run Script…") { Kraken.ScriptHost.choose(layout: layout) })
            entries.append(MenuEntry(title: "Stop Scripts") { Kraken.ScriptHost.stopScripts() })
          #endif
          return entries + [
            MenuEntry.separator,
            MenuEntry(title: "Quit Akari", shortcut: "⌘Q") { Self.quit() },
          ]
        case .edit:
          let layout = layout
          return [
            MenuEntry(title: "Undo", shortcut: "⌘Z") { layout.undo() },
            MenuEntry(title: "Redo", shortcut: "⇧⌘Z") { layout.redo() },
            MenuEntry.separator,
            MenuEntry(title: "Preferences…", shortcut: "⌘,") { openPreferences() },
          ]
        case .render:
          let settings = settings
          let renderJob = renderJob
          let renders: [MenuEntry] = [
            MenuEntry(title: "Render Image", shortcut: "F12") { renderJob.renderImage() },
            MenuEntry(title: "Render Animation", shortcut: "⌃F12") { renderJob.renderAnimation() },
            MenuEntry(title: "View Render",
                      shortcut: "F11",
                      checked: renderJob.showsResult) { renderJob.toggleResult() },
            MenuEntry.separator,
          ]
          let qualities: [MenuEntry] = RenderQuality.allCases.map
          { q in
            MenuEntry(title: "\(q) Quality", checked: settings.current.quality == q)
            {
              settings.applyPreset(q)
            }
          }

          let upscalers: [MenuEntry] = Upscaler.allCases.map
          { u in
            MenuEntry(title: "\(u) Upscaler", checked: settings.current.upscaler == u)
            {
              settings.edit { $0.upscaler = u }
            }
          }

          let generation = MenuEntry(title: "Frame Generation", checked: settings.current.generatesFrames)
          {
            settings.edit { $0.generatesFrames.toggle() }
          }

          return renders + qualities + [MenuEntry.separator] + upscalers
            + (Akari.FrameDriver.canGenerateFrames ? [generation] : [])
        case .view:
          return [
            MenuEntry(title: "Camera",
                      shortcut: "Numpad 0",
                      checked: renderJob.lookingThrough)
            {
              renderJob.toggleCameraView()
            },
            MenuEntry(title: "Orthographic",
                      shortcut: "Numpad 5",
                      checked: layout.orthographic)
            {
              layout.toggleOrthographic()
            },
            MenuEntry.separator,
            MenuEntry(title: "Properties", checked: layout.isShown(.top) || layout.isShown(.side))
            {
              if layout.isShown(.top) || layout.isShown(.side)
              {
                showsProperties = false
              }
              else
              {
                showsProperties = true
                layout.bringBack([.top, .side])
              }
            },
          ] + editorEntries + [
            MenuEntry(title: "Object Assets", checked: showsObjects)
            {
              showsObjects.toggle()
              if showsObjects, areas.objectsWidth < Self.objectsMinimum { areas.objectsWidth = Self.objectsDefault }
            },
            MenuEntry(title: "Material Assets", checked: showsAssets)
            {
              showsAssets.toggle()
              if showsAssets, areas.assetsHeight < Self.assetsMinimum { areas.assetsHeight = Self.assetsDefault }
            },
            MenuEntry(title: "Statistics", checked: showsStatistics) { showsStatistics.toggle() },
            MenuEntry.separator,
            MenuEntry(title: "Info Log") { Kraken.InfoLog.show() },
          ]
        case .help:
          #if os(macOS)
            return [
              MenuEntry(title: "Splash Screen") { Kraken.Splash.show(layout) },
              MenuEntry(title: "About Akari") { showsAbout = true },
            ]
          #else
            return [MenuEntry(title: "About Akari") { showsAbout = true }]
          #endif
      }
    }

    private static func quit()
    {
      #if os(macOS)
        NSApplication.shared.terminate(nil)
      #endif
    }

    static let logo: URL? = Bundle.akari.url(forResource: "WabiLogo", withExtension: "png")
  }

  /// The top bar's menus.
  enum TopMenu: String, CaseIterable
  {
    case file = "File"
    case edit = "Edit"
    case render = "Render"
    case view = "View"
    case help = "Help"

    static let barPadding = 8
    /// Top bar colors.
    static let bar = Color(srgbWhite: 0.094)
    static let title = Color(srgbWhite: 0.855)
    static let tab = Color(srgbWhite: 0.6)
    static let selectedTab = Color(srgbWhite: 0.19)
    static let hoveredTab = Color(srgbWhite: 0.14)
    static let logoWidth = 28
    static let spacing = 2

    var width: Int
    {
      switch self
      {
        case .file: 38
        case .edit: 38
        case .render: 54
        case .view: 42
        case .help: 42
      }
    }

    /// Where its dropdown opens, under its title.
    var x: Int
    {
      Self.allCases.prefix { $0 != self }
        .reduce(Self.barPadding + Self.logoWidth + Self.spacing) { $0 + $1.width + Self.spacing }
    }
  }

  @MainActor
  struct MenuTitle: View
  {
    let title: String
    let width: Int
    let open: Bool
    let tap: () -> Void

    @State var hovered = false

    init(title: String,
         width: Int,
         open: Bool,
         tap: @escaping () -> Void)
    {
      self.title = title
      self.width = width
      self.open = open
      self.tap = tap
    }

    var body: some View
    {
      VStack(spacing: 0)
      {
        Text(title)
          .font(Properties.font)
          .foregroundColor(TopMenu.title)
          .frame(width: Double(width), height: Double(22))
          .background(RoundedRectangle(cornerRadius: 4)
            .fill(open || hovered ? Color(srgbWhite: 0.28) : Color.clear))
          .onHover { hovered = $0 }
          .onTapGesture { tap() }
      }
    }
  }

  /// A workspace tab along the top bar: layout, modeling, shading or sculpting.
  @MainActor
  struct WorkspaceTab: View
  {
    let title: String
    let selected: Bool
    let tap: () -> Void

    @State var hovered = false

    init(title: String,
         selected: Bool,
         tap: @escaping () -> Void)
    {
      self.title = title
      self.selected = selected
      self.tap = tap
    }

    var body: some View
    {
      Text(title)
        .font(Properties.font)
        .foregroundColor(selected ? Color.white : hovered ? TopMenu.title : TopMenu.tab)
        .padding(.horizontal, 10)
        .frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 4)
          .fill(selected ? TopMenu.selectedTab : hovered ? TopMenu.hoveredTab : Color.clear))
        .onHover { hovered = $0 }
        .onTapGesture { tap() }
    }
  }

  /// A dropdown of menu entries, each of which closes it once it runs.
  @MainActor
  struct MenuList: View
  {
    let entries: [MenuEntry]
    let dismiss: () -> Void
    /// The entry whose submenu is open beside the list.
    @State private var opened: Int?

    init(entries: [MenuEntry],
         dismiss: @escaping () -> Void)
    {
      self.entries = entries
      self.dismiss = dismiss
    }

    var body: some View
    {
      HStack(alignment: .top, spacing: 2)
      {
        column(entries, opened: opened) { opened = entries[$0].isSubmenu ? $0 : nil }
        if let opened, opened < entries.count
        {
          column(entries[opened].children)
            .padding(.top, entries[..<opened].reduce(0) { $0 + MenuRow.height(of: $1) })
        }
      }
    }

    private func column(_ entries: [MenuEntry],
                        opened: Int? = nil,
                        entered: @escaping (Int) -> Void = { _ in }) -> some View
    {
      VStack(alignment: .leading, spacing: 0)
      {
        ForEach(Array(entries.indices), id: \.self)
        { i in
          MenuRow(entry: entries[i],
                  isOpen: opened == i,
                  entered: { entered(i) },
                  dismiss: dismiss)
        }
      }
      .padding(4)
      .background(RoundedRectangle(cornerRadius: 5).fill(Properties.popup))
    }
  }

  @MainActor
  struct MenuRow: View
  {
    let entry: MenuEntry
    /// Whether the entry's submenu is open.
    let isOpen: Bool
    let entered: () -> Void
    let dismiss: () -> Void

    @State var hovered = false

    private static let width = 200

    static func height(of entry: MenuEntry) -> Int
    {
      entry.isSeparator ? 9 : 22
    }

    init(entry: MenuEntry,
         isOpen: Bool,
         entered: @escaping () -> Void,
         dismiss: @escaping () -> Void)
    {
      self.entry = entry
      self.isOpen = isOpen
      self.entered = entered
      self.dismiss = dismiss
    }

    var body: some View
    {
      VStack(spacing: 0)
      {
        if entry.isSeparator
        {
          Rectangle()
            .fill(Color(srgbWhite: 0.24))
            .frame(width: Double(Self.width - 12), height: Double(1))
            .padding(.vertical, 4)
        }
        else
        {
          HStack(spacing: 6)
          {
            VStack(spacing: 0)
            {
              if entry.checked == true
              {
                CheckMark()
                  .stroke(Properties.text, style: StrokeStyle(width: 1.4))
                  .frame(width: 8, height: 7)
              }
            }
            .frame(width: 12)
            Text(entry.title)
              .font(Properties.font)
              .foregroundColor(Properties.text)
              .frame(minWidth: 0.0, maxWidth: .infinity, alignment: .leading)
            Text(entry.shortcutText)
              .font(Properties.font)
              .foregroundColor(Color(srgbWhite: 0.55))
            if entry.isSubmenu
            {
              DisclosureChevron(expanded: false)
                .stroke(Properties.label, style: StrokeStyle(width: 1.2))
                .frame(width: 8, height: 8)
            }
          }
          .padding(.horizontal, 6)
          .frame(width: Double(Self.width), height: Double(22))
          .background(RoundedRectangle(cornerRadius: 3).fill(hovered
              || isOpen ? Properties.accent : Color.clear))
          .onHover
          { inside in
            hovered = inside
            if inside { entered() }
          }
          .onTapGesture
          {
            guard !entry.isSubmenu else { return entered() }

            dismiss()

            // The menu is off the screen before its command runs, which may hold everything up with a dialog. A timer is
            // used because a dialog opened from the main queue would keep the queue from running until it closed.
            nonisolated(unsafe) let action = entry.action
            _ = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: false)
            { _ in MainActor.assumeIsolated { action() } }
          }
        }
      }
    }
  }
}
