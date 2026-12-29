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

public extension Game
{
  /// What a controller holds at one moment.
  struct Pad: Equatable, Sendable
  {
    /// Whose names the buttons go by, for showing which one to press.
    public enum Family: String, Sendable
    {
      case xbox
      case playstation
      case nintendo
    }

    public var name = ""
    public var family = Family.xbox
    /// The buttons that are down, by where they sit: PadSouth, PadEast, PadWest, PadNorth, PadL1, PadR1, PadL2, PadR2,
    /// PadL3, PadR3, PadUp, PadDown, PadLeft, PadRight, PadMenu, PadOptions and PadHome.
    public var held: Set<String> = []
    /// The sticks, with x to the right and y up, each at most one long.
    public var left = SIMD2<Double>.zero
    public var right = SIMD2<Double>.zero

    /// Whether anyone is touching it.
    var isUsed: Bool
    {
      !held.isEmpty
        || left != .zero
        || right != .zero
    }

    /// Takes out the slack around a stick's middle and stretches the rest, so that its rim is always full tilt.
    static func eased(_ stick: SIMD2<Double>,
                      full: Double = 0.95) -> SIMD2<Double>
    {
      let slack = 0.14
      let far = (stick * stick).sum().squareRoot()
      guard far > slack else { return .zero }

      return stick / far * min((far - slack) / (full - slack), 1)
    }
  }
}

#if os(macOS)
  import AppKit
  import CoreHaptics
  import GameController
  import IOKit.hid

  extension Game
  {
    /// The controllers that are connected. They are picked up as they come and go, so nothing has to be set up.
    @MainActor
    final class Pads
    {
      static let shared = Pads()

      private let others = OtherPads()
      /// The controller that was touched last, when there is more than one.
      private var last: ObjectIdentifier?

      /// The motors of each controller that the framework knows, started the first time it shakes.
      private var motors: [ObjectIdentifier: CHHapticEngine] = [:]
      /// Whether the controller shakes along with the game.
      var vibrates = true
      /// Whether controllers are left alone, neither read nor shaken.
      var ignoresPads = false

      /// Called with the controller that would play now, or nil, each time one comes or goes.
      var onChange: ((Pad?) -> Void)?
      {
        didSet { onChange?(read()) }
      }

      private init()
      {
        others.onChange = { [weak self] in self?.changed() }
        for name in [
          Notification.Name.GCControllerDidConnect,
          .GCControllerDidDisconnect,
        ]
        {
          NotificationCenter.default.addObserver(forName: name,
                                                 object: nil,
                                                 queue: .main)
          { _ in
            MainActor.assumeIsolated { Pads.shared.changed() }
          }
        }
      }

      private func changed()
      {
        let ids = Set(GCController.controllers().map { ObjectIdentifier($0) })
        motors = motors.filter { ids.contains($0.key) }
        onChange?(read())
      }

      /// Shakes the controller in use, from a tap at 0.1 to a quake at 1.
      func shake(_ amount: Double)
      {
        guard vibrates, !ignoresPads, amount > 0, let last else { return }

        let strength = min(0.25 + 0.75 * amount, 1)
        let seconds = 0.09 + 0.32 * min(amount, 1)
        guard let controller = GCController.controllers().first(where: { ObjectIdentifier($0) == last })
        else
        {
          others.shake(last,
                       strength: strength,
                       seconds: seconds)
          return
        }

        if motors[last] == nil
        {
          motors[last] = controller.haptics?.createEngine(withLocality: .default)
          motors[last]?.isAutoShutdownEnabled = true
        }
        guard let motor = motors[last] else { return }

        let event = CHHapticEvent(eventType: .hapticContinuous,
                                  parameters: [
                                    CHHapticEventParameter(parameterID: .hapticIntensity,
                                                           value: Float(strength)),
                                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.35),
                                  ],
                                  relativeTime: 0,
                                  duration: seconds)
        do
        {
          try motor.start()
          try motor.makePlayer(with: CHHapticPattern(events: [event], parameters: [])).start(atTime: 0)
        }
        catch { motors[last] = nil }
      }

      /// Returns what the controller in use holds now, or nil when none is connected. It holds nothing while another app
      /// is in front.
      func read() -> Pad?
      {
        guard !ignoresPads else { return nil }

        var pads = GCController.controllers().compactMap
        { controller in
          Self.pad(controller).map { (id: ObjectIdentifier(controller), pad: $0) }
        }
        pads += others.read()
        guard let pick = pads.first(where: { $0.pad.isUsed }) ?? pads.first(where: { $0.id == last }) ?? pads.first
        else { return nil }

        last = pick.id
        guard !NSApplication.shared.isActive else { return pick.pad }

        var idle = Pad()
        idle.name = pick.pad.name
        idle.family = pick.pad.family
        return idle
      }

      private static func pad(_ controller: GCController) -> Pad?
      {
        guard let now = controller.extendedGamepad else { return nil }

        var pad = Pad()
        pad.name = controller.vendorName ?? controller.productCategory
        let kind = controller.productCategory
        pad.family = kind.contains("Dual") ? .playstation : kind.contains("Switch")
          || kind.contains("Joy-Con") ? .nintendo : .xbox
        let buttons: [(String, GCControllerButtonInput?)] = [
          ("PadSouth", now.buttonA),
          ("PadEast", now.buttonB),
          ("PadWest", now.buttonX),
          ("PadNorth", now.buttonY),
          ("PadL1", now.leftShoulder),
          ("PadR1", now.rightShoulder),
          ("PadL2", now.leftTrigger),
          ("PadR2", now.rightTrigger),
          ("PadL3", now.leftThumbstickButton),
          ("PadR3", now.rightThumbstickButton),
          ("PadUp", now.dpad.up),
          ("PadDown", now.dpad.down),
          ("PadLeft", now.dpad.left),
          ("PadRight", now.dpad.right),
          ("PadMenu", now.buttonMenu),
          ("PadOptions", now.buttonOptions),
          ("PadHome", now.buttonHome),
        ]
        pad.held = Set(buttons.filter { $0.1?.isPressed == true }.map(\.0))
        pad.left = Pad.eased(SIMD2(Double(now.leftThumbstick.xAxis.value), Double(now.leftThumbstick.yAxis.value)))
        pad.right = Pad.eased(SIMD2(Double(now.rightThumbstick.xAxis.value), Double(now.rightThumbstick.yAxis.value)))
        return pad
      }
    }
  }

  /// The controllers that macOS connects but its game controller framework doesn't know, like many made for the Switch.
  /// They are read straight from the reports that they send.
  @MainActor
  private final class OtherPads
  {
    /// One controller and what its buttons and axes last said.
    private final class Device
    {
      let name: String
      let family: Game.Pad.Family
      var buttons: Set<Int> = []
      var axes: [Int: Double] = [:]
      /// The way the pad with four arrows points in steps of 45 degrees from the top, or nil at rest.
      var hat: Int?
      /// What drives its light and its motors, for one that speaks the way Nintendo's pads do.
      let motors: SwitchMotors?
      /// Whether the framework says that it knows the controller. It says so of some that it then never hands over.
      let isClaimed: Bool
      let connected = Date()

      init(_ device: IOHIDDevice)
      {
        name = IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String ?? "Controller"
        isClaimed = GCController.supportsHIDDevice(device)
        let maker = IOHIDDeviceGetProperty(device, kIOHIDVendorIDKey as CFString) as? Int ?? 0
        // Sony's own pads, then Nintendo's and those Hori makes for the Switch.
        family = maker == 0x054C ? .playstation : maker == 0x057E || maker == 0x0F0D ? .nintendo : .xbox
        let out = IOHIDDeviceGetProperty(device, kIOHIDMaxOutputReportSizeKey as CFString) as? Int ?? 0
        motors = family == .nintendo && out >= SwitchMotors.length ? SwitchMotors(device) : nil
      }
    }

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private var devices: [IOHIDDevice: Device] = [:]
    {
      didSet
      {
        onChange?()
        // By then it is clear which ones the framework took.
        Timer.scheduledTimer(withTimeInterval: 2, repeats: false)
        { [weak self] _ in
          MainActor.assumeIsolated { self?.onChange?() }
        }
      }
    }

    /// Called each time a controller comes or goes.
    var onChange: (() -> Void)?

    /// The buttons in the order that these controllers count them.
    private static let names = [
      "PadSouth",
      "PadEast",
      "PadWest",
      "PadNorth",
      "PadL1",
      "PadR1",
      "PadL2",
      "PadR2",
      "PadOptions",
      "PadMenu",
      "PadL3",
      "PadR3",
      "PadHome",
    ]

    init()
    {
      let kinds = [
        kHIDUsage_GD_GamePad,
        kHIDUsage_GD_Joystick,
      ].map
      { kind in
        [
          kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop,
          kIOHIDDeviceUsageKey: kind,
        ]
      }
      IOHIDManagerSetDeviceMatchingMultiple(manager, kinds as CFArray)
      let this = Unmanaged.passUnretained(self).toOpaque()
      IOHIDManagerRegisterDeviceMatchingCallback(manager, { this, _, _, device in
        guard let this else { return }

        let pads = Unmanaged<OtherPads>.fromOpaque(this).takeUnretainedValue()
        MainActor.assumeIsolated { pads.devices[device] = Device(device) }
      }, this)
      IOHIDManagerRegisterDeviceRemovalCallback(manager, { this, _, _, device in
        guard let this else { return }

        let pads = Unmanaged<OtherPads>.fromOpaque(this).takeUnretainedValue()
        MainActor.assumeIsolated { pads.devices[device] = nil }
      }, this)
      IOHIDManagerRegisterInputValueCallback(manager, { this, _, _, value in
        guard let this else { return }

        let pads = Unmanaged<OtherPads>.fromOpaque(this).takeUnretainedValue()
        MainActor.assumeIsolated { pads.take(value) }
      }, this)
      IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
      IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    private func take(_ value: IOHIDValue)
    {
      let element = IOHIDValueGetElement(value)
      guard let device = devices[IOHIDElementGetDevice(element)] else { return }

      let page = Int(IOHIDElementGetUsagePage(element))
      let usage = Int(IOHIDElementGetUsage(element))
      let low = IOHIDElementGetLogicalMin(element)
      let high = IOHIDElementGetLogicalMax(element)
      let now = IOHIDValueGetIntegerValue(value)
      if page == kHIDPage_Button
      {
        if now != 0 { device.buttons.insert(usage) } else { device.buttons.remove(usage) }
      }
      else if page == kHIDPage_GenericDesktop, usage == kHIDUsage_GD_Hatswitch
      {
        device.hat = now >= low && now <= high ? (now - low) * 8 / max(high - low + 1, 1) : nil
      }
      else if page == kHIDPage_GenericDesktop, high > low
      {
        device.axes[usage] = Double(now - low) / Double(high - low) * 2 - 1
      }
    }

    /// The controllers that the framework didn't hand over, once it has had a moment to.
    private var unclaimed: [Device]
    {
      let known = GCController.controllers().filter { $0.extendedGamepad != nil }
      let claimed = devices.values.filter(\.isClaimed)
      let now = Date()
      return devices.values.filter
      { device in
        guard device.isClaimed else { return true }

        return known.count < claimed.count
          && !known.contains { $0.vendorName == device.name }
          && now.timeIntervalSince(device.connected) > 1.5
      }
    }

    /// Shakes the controller that `read` gave this id.
    func shake(_ id: ObjectIdentifier,
               strength: Double,
               seconds: Double)
    {
      devices.values.first { ObjectIdentifier($0) == id }?.motors?.shake(strength, seconds)
    }

    func read() -> [(id: ObjectIdentifier, pad: Game.Pad)]
    {
      unclaimed.map
      { device in
        device.motors?.greet()
        var pad = Game.Pad()
        pad.name = device.name
        pad.family = device.family
        for button in device.buttons where button >= 1 && button <= Self.names.count
        {
          pad.held.insert(Self.names[button - 1])
        }
        if let hat = device.hat
        {
          if [7, 0, 1].contains(hat) { pad.held.insert("PadUp") }
          if [1, 2, 3].contains(hat) { pad.held.insert("PadRight") }
          if [3, 4, 5].contains(hat) { pad.held.insert("PadDown") }
          if [5, 6, 7].contains(hat) { pad.held.insert("PadLeft") }
        }

        /// Their y runs down, and their rims fall short of the numbers they could send.
        func stick(_ x: Int,
                   _ y: Int) -> SIMD2<Double>
        {
          Game.Pad.eased(SIMD2(device.axes[x] ?? 0, -(device.axes[y] ?? 0)),
                         full: 0.7)
        }
        pad.left = stick(kHIDUsage_GD_X, kHIDUsage_GD_Y)
        pad.right = device.axes[kHIDUsage_GD_Rx] != nil
          ? stick(kHIDUsage_GD_Rx, kHIDUsage_GD_Ry)
          : stick(kHIDUsage_GD_Z, kHIDUsage_GD_Rz)
        return (ObjectIdentifier(device), pad)
      }
    }
  }

  /// The light and the motors of a controller that speaks the way Nintendo's do. It is told what to do on a queue of its
  /// own, since a report over Bluetooth can take a while to go out.
  private final class SwitchMotors: @unchecked Sendable
  {
    /// How long every report to it is.
    static let length = 49

    private let device: IOHIDDevice
    private let queue = DispatchQueue(label: "foundation.wabi.akari.pad")
    private var count: UInt8 = 0
    private var strength = 0.0
    private var ends = DispatchTime.now()
    private var isShaking = false
    private var hasGreeted = false

    init(_ device: IOHIDDevice)
    {
      self.device = device
    }

    /// Tells the controller that it is in use, the first time this is called.
    func greet()
    {
      queue.async
      { [self] in
        guard !hasGreeted else { return }

        hasGreeted = true
        // The first of its four lights says that it is player one, in place of searching for someone to play with.
        send(1, 0, [0x30, 0x01])
        // Its motors stay off until they are asked for.
        send(1, 0, [0x48, 0x01])
      }
    }

    func shake(_ strength: Double,
               _ seconds: Double)
    {
      queue.async
      { [self] in
        let now = DispatchTime.now()
        // A light knock doesn't cut a quake short.
        self.strength = now < ends ? max(self.strength, strength) : strength
        ends = max(ends, now + seconds)
        guard !isShaking else { return }

        isShaking = true
        turn()
      }
    }

    /// Keeps the motors going, since they stop by themselves when they hear nothing.
    private func turn()
    {
      guard DispatchTime.now() < ends
      else
      {
        isShaking = false
        send(0x10, 0)
        return
      }

      send(0x10, strength)
      queue.asyncAfter(deadline: .now() + 0.035) { [self] in turn() }
    }

    /// Sends one report with how hard both motors turn from 0 to 1, and an order to follow.
    private func send(_ id: UInt8,
                      _ strength: Double,
                      _ order: [UInt8] = [])
    {
      let level = Int((min(max(strength, 0), 1) * 100).rounded())
      let motor: [UInt8] = level == 0
        ? [0x00, 0x01, 0x40, 0x40]
        : [
          0x74,
          UInt8(level * 2),
          0x3D | (level % 2 == 1 ? 0x80 : 0),
          UInt8(0x40 + level / 2),
        ]
      var report = [
        id,
        count & 15,
      ] + motor + motor + order
      count &+= 1
      report += [UInt8](repeating: 0, count: Self.length - report.count)
      IOHIDDeviceSetReport(device,
                           kIOHIDReportTypeOutput,
                           CFIndex(id),
                           report,
                           report.count)
    }
  }
#endif
