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
import CxxStdlib
import Foundation
import HdAkari
import HydraKit
import SwiftCrossUI
#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

extension Kraken.LayoutView
{
  func begin(_ kind: Modal.Kind,
             axis: Int? = nil,
             plane: Bool = false,
             along: SIMD3<Double>? = nil,
             confirmOnRelease: Bool = false)
  {
    guard let pivot = layout.pivot
    else
    {
      layout.status = "Nothing selected"
      return
    }

    var next = Modal(kind: kind,
                     axis: axis,
                     plane: plane,
                     along: along,
                     start: bounds.contains(mouse) ? mouse : CGPoint(x: bounds.midX, y: bounds.midY),
                     pivot: pivot,
                     confirmOnRelease: confirmOnRelease)
    if layout.mode == .edit
    {
      guard let mesh = layout.mesh, !mesh.verts.isEmpty || kind == .inset else { return }
      if kind == .crease, mesh.selectedEdgeList.isEmpty
      {
        layout.status = "No edges selected"
        return
      }

      if kind == .bevel
      {
        guard !mesh.bevelEdges.isEmpty || !mesh.verts.isEmpty
        else
        {
          layout.status = "Nothing selected"
          return
        }

        next.bevel = Kraken.Bevel.recent
        next.bevel.vertices = false
        next.reference = mesh.bevelReference
        next.bevel.width = next.reference * 0.2
      }

      layout.lastBevel = nil
      next.mesh = mesh
    }
    else
    {
      for path in layout.selection
      {
        if let placement = layout.placements[path] { next.originals[path] = placement }
      }

      guard !next.originals.isEmpty else { return }
    }

    layout.checkpoint("\(kind)".capitalized)
    layout.dragging = .modal
    modal = next
    update()
  }

  func begin(_ handle: Handle)
  {
    switch handle
    {
      case let .move(i): begin(.translate,
                               axis: i,
                               confirmOnRelease: true)
      case let .plane(i): begin(.translate,
                                axis: i,
                                plane: true,
                                confirmOnRelease: true)
      case .free: begin(.translate, confirmOnRelease: true)
      case let .rotate(i): begin(.rotate,
                                 axis: i,
                                 confirmOnRelease: true)
      case .view: begin(.rotate, confirmOnRelease: true)
      case let .scale(i): begin(.scale,
                                axis: i,
                                confirmOnRelease: true)
      case .uniform: begin(.scale, confirmOnRelease: true)
    }
  }

  func extrude()
  {
    var direction: SIMD3<Float>?
    layout.editMesh { mesh, _ in direction = mesh.extrude() }
    let world = layout.meshWorld
    let along = direction.map
    { d -> SIMD3<Double> in
      let v = world * SIMD4(SIMD3<Double>(d), 0)
      return Akari.Math.unit(SIMD3(v.x, v.y, v.z))
    }

    begin(.translate, along: along)
  }

  func duplicate()
  {
    if layout.mode == .edit
    {
      var made = false
      layout.editMesh { mesh, _ in made = mesh.duplicate() }
      if made { begin(.translate) }
    }
    else
    {
      layout.duplicateSelected { [weak self] in self?.begin(.translate) }
    }
  }

  private static func closest(on base: SIMD3<Double>,
                              _ axis: SIMD3<Double>,
                              to ray: (origin: SIMD3<Double>, direction: SIMD3<Double>)) -> SIMD3<Double>
  {
    let w = base - ray.origin
    let a = Akari.Math.dot(axis, axis)
    let b = Akari.Math.dot(axis, ray.direction)
    let c = Akari.Math.dot(ray.direction, ray.direction)
    let d = Akari.Math.dot(axis, w)
    let e = Akari.Math.dot(ray.direction, w)
    let denominator = a * c - b * b
    guard abs(denominator) > 1e-12 else { return base }
    return base + axis * ((b * e - c * d) / denominator)
  }

  static func hit(_ base: SIMD3<Double>,
                  _ normal: SIMD3<Double>,
                  _ ray: (origin: SIMD3<Double>, direction: SIMD3<Double>)) -> SIMD3<Double>?
  {
    let denominator = Akari.Math.dot(normal, ray.direction)
    guard abs(denominator) > 1e-9 else { return nil }
    return ray.origin + ray.direction * (Akari.Math.dot(normal, base - ray.origin) / denominator)
  }

  private static func translation(_ t: SIMD3<Double>) -> Akari.Math.Double4x4
  {
    var m = Akari.Math.Double4x4.identity
    m.columns.3 = SIMD4(t, 1)
    return m
  }

  private static func around(_ c: SIMD3<Double>,
                             _ m: Akari.Math.Double3x3) -> Akari.Math.Double4x4
  {
    let linear = Akari.Math.Double4x4(columns: (SIMD4(m.columns.0, 0), SIMD4(m.columns.1, 0), SIMD4(m.columns.2, 0),
                                                SIMD4(0, 0, 0, 1)))
    return translation(c) * linear * translation(-c)
  }

  private static func outer(_ a: SIMD3<Double>) -> Akari.Math.Double3x3
  {
    Akari.Math.Double3x3(columns: (a * a.x, a * a.y, a * a.z))
  }

  private static func screenAngle(_ p: CGPoint,
                                  around c: CGPoint) -> Double
  {
    atan2(-Double(p.y - c.y), Double(p.x - c.x))
  }

  /// The world space change that the modal's pointer and typed number make, and what the header says about it.
  private func delta(_ modal: Modal,
                     _ camera: Kraken.ViewCamera) -> (Akari.Math.Double4x4, String)
  {
    let numeric = Double(modal.numeric == "-" ? "" : modal.numeric)
    let snapping = snapping
    let c = modal.pivot
    let center = camera.project(c) ?? CGPoint(x: bounds.midX, y: bounds.midY)
    let axis = axisVector(modal)
    let names = [
      "X",
      "Y",
      "Z",
    ]
    let along = modal.along != nil ? " along normal"
      : modal.axis.map { " \(modal.plane ? "locking" : "along") \(modal.local ? "local" : "global") \(names[$0])" } ?? ""
    switch modal.kind
    {
      case .translate:
        var move = SIMD3<Double>.zero
        if let numeric
        {
          move = (axis ?? self.axis(0)) * numeric * layout.unit
        }
        else if let axis, !modal.plane
        {
          move = Self.closest(on: c,
                              axis,
                              to: camera.ray(mouse)) - Self.closest(on: c,
                                                                    axis,
                                                                    to: camera.ray(modal.start))
        }
        else
        {
          let normal = modal.plane ? (axis ?? camera.forward) : camera.forward
          if let a = Self.hit(c, normal, camera.ray(modal.start)), let b = Self.hit(c, normal, camera.ray(mouse))
          {
            move = b - a
          }
        }

        if snapping
        {
          let unit = layout.unit
          if let axis, !modal.plane { move = axis * (Akari.Math.dot(move, axis) / unit).rounded() * unit }
          else { move = (move / unit).rounded(.toNearestOrAwayFromZero) * unit }
        }

        let meters = move / layout.unit
        let text = axis != nil && !modal.plane
          ? String(format: "D: %.4g m", Akari.Math.dot(meters, axis!))
          : String(format: "Dx %.4g m  Dy %.4g m  Dz %.4g m",
                   Akari.Math.dot(meters, self.axis(0)),
                   Akari.Math.dot(meters, self.axis(1)),
                   Akari.Math.dot(meters, self.axis(2)))
        return (Self.translation(move), text + along + (modal.numeric.isEmpty ? "" : "  [\(modal.numeric)]"))
      case .rotate:
        var angle = Self.screenAngle(mouse, around: center) - Self.screenAngle(modal.start, around: center)
        let k = axis.flatMap { modal.plane ? nil : $0 } ?? camera.forward
        if Akari.Math.dot(k, camera.forward) > 0 { angle = -angle }
        if let numeric { angle = numeric * .pi / 180 }
        if snapping { angle = (angle / (5 * .pi / 180)).rounded() * 5 * .pi / 180 }
        let rotation = Akari.Math.Double3x3(Akari.Math.QuaternionDouble(angle: angle,
                                                                        axis: Akari.Math.unit(k)))
        return (Self.around(c, rotation), String(format: "Rot: %.4g°", angle * 180 / .pi) + along)
      case .scale:
        let start = max(hypot(modal.start.x - center.x, modal.start.y - center.y), 5)
        var factor = numeric ?? Double(hypot(mouse.x - center.x, mouse.y - center.y) / start)
        if snapping { factor = (factor * 10).rounded() / 10 }
        let identity = Akari.Math.Double3x3.identity
        let m: Akari.Math.Double3x3 = if let axis
        {
          modal.plane ? identity * factor + Self.outer(axis) * (1 - factor) : identity + Self.outer(axis) * (factor - 1)
        }
        else
        {
          identity * factor
        }

        return (Self.around(c, m), String(format: "Scale: %.4g", factor) + along)
      case .inset:
        let start = max(hypot(modal.start.x - center.x, modal.start.y - center.y), 5)
        let amount = numeric ?? max(0, 1 - Double(hypot(mouse.x - center.x, mouse.y - center.y) / start))
        return (Akari.Math.Double4x4.identity, String(format: "Thickness: %.3g", amount))
      case .crease:
        let amount = creaseAmount(modal, center: center)
        let typed = modal.numeric.isEmpty ? "" : "  [\(modal.numeric)]"
        return (Akari.Math.Double4x4.identity, String(format: "Crease: %+.3f", amount) + typed)
      case .bevel:
        let b = modal.bevel
        let isPercent = b.widthType == .percent
        let width = String(format: isPercent ? "%.0f%%" : "%.4g", isPercent ? b.width * 100 : b.width)
        return (Akari.Math.Double4x4.identity,
                "\(b.vertices ? "Vertex " : "")Bevel  Width: \(width)  Segments: \(b.segments)"
                  + String(format: "  Profile: %.2f", b.profile)
                  + (modal.profiling ? "  [shaping profile]" : "")
                  + (modal.numeric.isEmpty ? "" : "  [\(modal.numeric)]"))
    }
  }

  /// Starts a bevel of the selected edges, or of the selected points alone.
  func beginBevel(vertices: Bool)
  {
    begin(.bevel)
    guard var modal, modal.kind == .bevel else { return }

    modal.bevel.vertices = vertices
    self.modal = modal
    update()
  }

  /// How far the pointer is from the pivot, compared with where the bevel began.
  func bevelRaw(_ modal: Modal) -> Double
  {
    guard let camera else { return 1 }

    let center = camera.project(modal.pivot) ?? CGPoint(x: bounds.midX, y: bounds.midY)
    let start = max(hypot(modal.start.x - center.x, modal.start.y - center.y), 5)
    return Double(hypot(mouse.x - center.x, mouse.y - center.y) / start)
  }

  /// The drag moves the width, or the profile once p is pressed. Shift slows it to a tenth.
  private func steerBevel(_ modal: inout Modal)
  {
    let raw = bevelRaw(modal)
    #if os(macOS)
      let fine = NSEvent.modifierFlags.contains(.shift)
    #else
      let fine = false
    #endif
    if fine, modal.fine == nil { modal.fine = (raw, modal.dragged) }
    if !fine, let held = modal.fine
    {
      modal.slack = held.value + (raw - held.raw) * 0.1 - raw
      modal.fine = nil
    }
    modal.dragged = modal.fine.map { $0.value + (raw - $0.raw) * 0.1 } ?? raw + modal.slack

    if modal.profiling
    {
      modal.bevel.profile = Float(min(max(modal.dragged * 0.5, 0), 1))
    }
    else if let typed = Double(modal.numeric == "-" ? "" : modal.numeric)
    {
      modal.bevel.width = Float(max(typed, 0)) / (modal.bevel.widthType == .percent ? 100 : 1)
    }
    else
    {
      let width = max(modal.dragged, 0) * 0.2
      modal.bevel.width = modal.bevel.widthType == .percent ? Float(min(width, 1)) : Float(width) * modal.reference
    }
  }

  /// P swaps the drag between width and profile, picking up from where the other left off.
  func toggleBevelProfile(_ modal: inout Modal)
  {
    modal.profiling.toggle()
    modal.fine = nil
    let target = modal.profiling ? Double(modal.bevel.profile) * 2
      : Double(modal.bevel.width) / Double(modal.bevel.widthType == .percent ? 1 : modal.reference) / 0.2
    modal.dragged = target
    modal.slack = target - bevelRaw(modal)
  }

  /// How far a crease drag shifts the selected creases. It is 0 where the drag began, 1 at twice that distance, and
  /// down to -1 at its middle.
  private func creaseAmount(_ modal: Modal,
                            center: CGPoint) -> Double
  {
    if let typed = Double(modal.numeric == "-" ? "" : modal.numeric) { return min(max(typed, -1), 1) }
    let start = max(hypot(modal.start.x - center.x, modal.start.y - center.y), 5)
    var amount = min(max(Double(hypot(mouse.x - center.x, mouse.y - center.y) / start) - 1, -1), 1)
    if snapping { amount = (amount * 10).rounded() / 10 }
    return amount
  }

  func update()
  {
    guard let modal, let camera else { return }
    let (d, text) = delta(modal, camera)
    layout.readout = text
    if modal.kind == .crease, var mesh = modal.mesh
    {
      let center = camera.project(modal.pivot) ?? CGPoint(x: bounds.midX, y: bounds.midY)
      mesh.shiftCrease(by: Float(creaseAmount(modal, center: center)), from: modal.mesh?.creases ?? [:])
      layout.mesh = mesh
      layout.writeMesh()
      return
    }

    if modal.kind == .bevel, var mesh = modal.mesh
    {
      var modal = modal
      steerBevel(&modal)
      mesh.bevel(modal.bevel)
      self.modal = modal
      layout.readout = delta(modal, camera).1
      layout.mesh = mesh
      layout.writeMesh()
      return
    }

    if modal.kind == .inset, var mesh = modal.mesh
    {
      let center = camera.project(modal.pivot) ?? CGPoint(x: bounds.midX, y: bounds.midY)
      let start = max(hypot(modal.start.x - center.x, modal.start.y - center.y), 5)
      let amount = Double(modal.numeric).map(\.self) ?? max(0, 1 - Double(hypot(mouse.x - center.x, mouse.y - center.y) / start))
      mesh.inset(Float(amount))
      layout.mesh = mesh
      layout.writeMesh()
      return
    }

    if var mesh = modal.mesh
    {
      let world = layout.meshWorld
      let m = world.inverse * d * world
      for v in mesh.verts
      {
        let p = m * SIMD4(SIMD3<Double>(mesh.points[v]), 1)
        mesh.points[v] = SIMD3<Float>(SIMD3(p.x, p.y, p.z))
      }

      layout.mesh = mesh
      layout.writeMesh()
    }
    else
    {
      layout.setLocals(modal.originals.mapValues { $0.parent.inverse * d * $0.world })
    }
  }

  func confirm()
  {
    if let modal, modal.kind == .bevel, let before = modal.mesh
    {
      Kraken.Bevel.recent = modal.bevel
      layout.lastBevel = Kraken.Bevel.Last(before: before,
                                           settings: modal.bevel)
    }
    modal = nil
    layout.dragging = nil
    layout.readout = ""
    layout.refresh()
  }

  func cancel()
  {
    guard let modal else { return }
    if let mesh = modal.mesh
    {
      layout.mesh = mesh
      layout.writeMesh()
    }
    else
    {
      layout.setLocals(modal.originals.mapValues(\.local))
    }

    self.modal = nil
    layout.dragging = nil
    layout.readout = ""
  }
}
