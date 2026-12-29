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

// `make universe` opens the screen, and `make bundle` and `make run` call prepare and link.

let usage = """
  universe            pick where each dependency comes from
  universe prepare    clones any missing folder and returns dropped ones to swiftpm, before it resolves
  universe link       has swiftpm build each dependency from its local folder, after it resolves
  universe unlink     returns every dependency to swiftpm
  universe sync       clones and checks out every folder universe.json names, converts a custom openusd
  universe status     prints universe.json's choices
  """

guard let workspace = Workspace(URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
else
{
  fputs("run universe from akari's folder, make universe does\n", stderr)
  exit(1)
}

// Each line shows as it is printed, even when make or tee sends it to a file.
setvbuf(stdout,
        nil,
        _IOLBF,
        0)

let operations = Operations(workspace: workspace)
let universe = workspace.load()

switch CommandLine.arguments.dropFirst().first
{
  case nil,
       "ui":
    guard isatty(STDIN_FILENO) != 0, isatty(STDOUT_FILENO) != 0
    else
    {
      fputs("make universe needs an interactive terminal\n", stderr)
      exit(1)
    }
    App(workspace).run()
  case "prepare":
    exit(operations.prepare(universe) ? 0 : 1)
  case "link":
    exit(operations.link(universe) ? 0 : 1)
  case "unlink":
    exit(operations.unlink() ? 0 : 1)
  case "sync":
    // This was asked for by hand, so a custom OpenUSD is always converted again from nothing.
    exit(operations.syncAll(universe,
                            reconvert: true) ? 0 : 1)
  case "status":
    if let openusd = universe.openusd { print("openusd     \(openusd.url) at \(openusd.ref)") }
    for (_, entry) in universe.dependencies.sorted(by: { $0.key < $1.key })
    {
      print("\(entry.name.padding(toLength: 28, withPad: " ", startingAt: 0)) \(entry.path)  \(entry.ref.isEmpty ? "default branch" : entry.ref)")
    }
    if universe.openusd == nil, universe.dependencies.isEmpty { print("akari builds exactly as its manifest says") }
  default:
    print(usage)
    exit(1)
}
