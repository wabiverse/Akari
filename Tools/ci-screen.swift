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

// Gives a CI machine a screen as large as the UI tests need, since Kraken's window opens as large as the screen and a
// small one cuts its panels off. Anywhere else it only lists the sizes the screen has. CI runs it as:
//   swift Tools/ci-screen.swift
import CoreGraphics
import Foundation

let needed = CGSize(width: 1470, height: 956)
let display = CGMainDisplayID()

func describe(_ mode: CGDisplayMode) -> String
{
  "\(mode.width) by \(mode.height)"
}

func fits(_ mode: CGDisplayMode) -> Bool
{
  mode.width >= Int(needed.width) && mode.height >= Int(needed.height)
}

/// Changes the screen for as long as the user stays logged in, since a change for the app alone ends with this script.
func change(to mode: CGDisplayMode) -> Bool
{
  var configuration: CGDisplayConfigRef?
  guard CGBeginDisplayConfiguration(&configuration) == .success else { return false }

  CGConfigureDisplayWithDisplayMode(configuration,
                                    display,
                                    mode,
                                    nil)
  return CGCompleteDisplayConfiguration(configuration, .forSession) == .success
}

let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
let modes = (CGDisplayCopyAllDisplayModes(display, options) as? [CGDisplayMode] ?? [])
  .filter { $0.isUsableForDesktopGUI() }
  .sorted { $0.width * $0.height < $1.width * $1.height }

print("the screen can be \(modes.map(describe).joined(separator: ", "))")
guard let current = CGDisplayCopyDisplayMode(display)
else
{
  print("there is no screen")
  exit(1)
}

print("it is \(describe(current)), and the tests need \(Int(needed.width)) by \(Int(needed.height))")
guard ProcessInfo.processInfo.environment["CI"] != nil, !fits(current) else { exit(0) }

guard let mode = modes.first(where: fits)
else
{
  print("no size is large enough")
  exit(1)
}

guard change(to: mode)
else
{
  print("the screen didn't change to \(describe(mode))")
  exit(1)
}

print("now it is \(describe(mode))")
