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

// makes the schemes swift-bundler generates ready to build and run in xcode, run by make xcode
//   swift Tools/xcode-support.swift Kraken
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let defaultApp = CommandLine.arguments.dropFirst().first ?? "Kraken"
let xcode = root.appendingPathComponent(".swiftpm/xcode")
let schemes = xcode.appendingPathComponent("xcshareddata/xcschemes")
let user = NSUserName()

func read(_ url: URL) -> String
{
  (try? String(contentsOf: url, encoding: .utf8)) ?? ""
}

func matches(_ pattern: String,
             in text: String) -> [String]
{
  guard let regex = try? NSRegularExpression(pattern: pattern,
                                             options: [.anchorsMatchLines]) else { return [] }
  let range = NSRange(text.startIndex..., in: text)
  return regex.matches(in: text, range: range).compactMap
  { match in
    Range(match.range(at: 1), in: text).map { String(text[$0]) }
  }
}

// the apps swift-bundler made schemes for, and the package and test targets they belong to
let manifest = read(root.appendingPathComponent("Package.swift"))
let apps = matches(#"^\[apps\.([^.\]]+)\]"#, in: read(root.appendingPathComponent("Bundler.toml")))
let package = matches(#"Package\(\s*name:\s*"([^"]+)""#, in: manifest).first ?? root.lastPathComponent
let tests = matches(#"\.testTarget\(\s*name:\s*"([^"]+)""#, in: manifest)
let products = matches(#"\.(?:library|executable)\(\s*name:\s*"([^"]+)""#, in: manifest)

/// sets an attribute on the first element of that name, adding it after the opening tag when missing
func attribute(_ text: String,
               _ element: String,
               _ name: String,
               _ value: String) -> String
{
  guard
    let start = text.range(of: "<\(element)"),
    let end = text[start.upperBound...].firstIndex(of: ">")
  else
  {
    return text
  }
  var tag = String(text[start.lowerBound ..< end])
  if let existing = tag.range(of: #"\b\#(name) = "[^"]*""#, options: .regularExpression)
  {
    tag.replaceSubrange(existing, with: "\(name) = \"\(value)\"")
  }
  else
  {
    tag = tag.replacingOccurrences(of: "<\(element)", with: "<\(element)\n      \(name) = \"\(value)\"")
  }
  return text.replacingCharacters(in: start.lowerBound ..< end, with: tag)
}

func testable(_ name: String) -> String
{
  """
           <TestableReference
              skipped = "NO">
              <BuildableReference
                 BuildableIdentifier = "primary"
                 BlueprintIdentifier = "\(name)"
                 BuildableName = "\(name)"
                 BlueprintName = "\(name)"
                 ReferencedContainer = "container:">
              </BuildableReference>
           </TestableReference>

  """
}

func patch(_ app: String)
{
  let url = schemes.appendingPathComponent("\(app).xcscheme")
  var text = read(url)
  guard !text.isEmpty else { return }

  // match run destination builds only the architecture of the mac or device being run on
  text = attribute(text,
                   "BuildAction",
                   "buildArchitectures",
                   "Automatic")

  // run and profile the release build, the debug build is too slow to render with
  text = attribute(text,
                   "LaunchAction",
                   "buildConfiguration",
                   "Release")
  text = attribute(text,
                   "ProfileAction",
                   "buildConfiguration",
                   "Release")

  // metal api validation off, it costs a lot of frame time
  text = attribute(text,
                   "LaunchAction",
                   "enableGPUValidationMode",
                   "1")
  if !text.contains("<MetalAPIValidationSettings")
  {
    let validation = """
            <MetalAPIValidationSettings
               isEnabled = "No">
            </MetalAPIValidationSettings>
         </LaunchAction>
      """
    if let close = text.range(of: "   </LaunchAction>")
    {
      text.replaceSubrange(close, with: validation)
    }
  }

  // the default app's scheme also runs the package tests
  let empty = text.range(of: #"<Testables>\s*</Testables>"#, options: .regularExpression)
  if app == defaultApp, !tests.isEmpty, let empty
  {
    text.replaceSubrange(empty, with: "<Testables>\n" + tests.map(testable).joined() + "      </Testables>")
  }

  do
  {
    try text.write(to: url,
                   atomically: true,
                   encoding: .utf8)
    print("✅ \(app).xcscheme release, metal api validation off, match run destination")
  }
  catch
  {
    print("❌ \(app).xcscheme \(error.localizedDescription)")
  }
}

/// xcode selects the -Package scheme it autocreates over the one the workspace state names
/// a real one on disk means nothing gets autocreated, it builds every product and runs the tests
func packageScheme()
{
  let url = schemes.appendingPathComponent("\(package)-Package.xcscheme")
  guard !FileManager.default.fileExists(atPath: url.path) else { return }

  let entries = products.map
  { name in
    """
             <BuildActionEntry
                buildForTesting = "YES"
                buildForRunning = "YES"
                buildForProfiling = "YES"
                buildForArchiving = "YES"
                buildForAnalyzing = "YES">
                <BuildableReference
                   BuildableIdentifier = "primary"
                   BlueprintIdentifier = "\(name)"
                   BuildableName = "\(name)"
                   BlueprintName = "\(name)"
                   ReferencedContainer = "container:">
                </BuildableReference>
             </BuildActionEntry>

    """
  }
  let text = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Scheme
       LastUpgradeVersion = "1300"
       version = "1.7">
       <BuildAction
          parallelizeBuildables = "YES"
          buildImplicitDependencies = "YES"
          buildArchitectures = "Automatic">
          <BuildActionEntries>
    \(entries.joined())      </BuildActionEntries>
       </BuildAction>
       <TestAction
          buildConfiguration = "Debug"
          selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
          selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
          shouldUseLaunchSchemeArgsEnv = "YES">
          <Testables>
    \(tests.map(testable).joined())      </Testables>
       </TestAction>
       <LaunchAction
          buildConfiguration = "Release"
          selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
          selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
          launchStyle = "0"
          useCustomWorkingDirectory = "NO"
          ignoresPersistentStateOnLaunch = "NO"
          debugDocumentVersioning = "YES"
          debugServiceExtension = "internal"
          enableGPUValidationMode = "1"
          allowLocationSimulation = "YES">
          <MetalAPIValidationSettings
             isEnabled = "No">
          </MetalAPIValidationSettings>
       </LaunchAction>
       <ProfileAction
          buildConfiguration = "Release"
          shouldUseLaunchSchemeArgsEnv = "YES"
          savedToolIdentifier = ""
          useCustomWorkingDirectory = "NO"
          debugDocumentVersioning = "YES">
       </ProfileAction>
       <AnalyzeAction
          buildConfiguration = "Debug">
       </AnalyzeAction>
       <ArchiveAction
          buildConfiguration = "Release"
          revealArchiveInOrganizer = "YES">
       </ArchiveAction>
    </Scheme>

    """

  do
  {
    try text.write(to: url,
                   atomically: true,
                   encoding: .utf8)
    print("✅ \(package)-Package.xcscheme builds \(products.joined(separator: ", "))")
  }
  catch
  {
    print("❌ \(package)-Package.xcscheme \(error.localizedDescription)")
  }
}

/// xcode lists schemes by orderHint, the default app goes first
func orderSchemes()
{
  let folder = xcode.appendingPathComponent("xcuserdata/\(user).xcuserdatad/xcschemes")
  let url = folder.appendingPathComponent("xcschememanagement.plist")
  var state = (try? Data(contentsOf: url))
    .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
  var hints = state["SchemeUserState"] as? [String: Any] ?? [:]

  func hint(_ name: String) -> Int
  {
    (hints["\(name)_^#shared#^_"] as? [String: Any])?["orderHint"] as? Int ?? 99
  }

  let shared = ((try? FileManager.default.contentsOfDirectory(atPath: schemes.path)) ?? [])
    .filter { $0.hasSuffix(".xcscheme") }
    .sorted
    {
      let first = ($0 != "\(defaultApp).xcscheme" ? 1 : 0, hint($0), $0)
      let second = ($1 != "\(defaultApp).xcscheme" ? 1 : 0, hint($1), $1)
      return first < second
    }
  for (order, name) in shared.enumerated()
  {
    var entry = hints["\(name)_^#shared#^_"] as? [String: Any] ?? [:]
    entry["orderHint"] = order
    hints["\(name)_^#shared#^_"] = entry
  }
  state["SchemeUserState"] = hints

  do
  {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let data = try PropertyListSerialization.data(fromPropertyList: state,
                                                  format: .xml,
                                                  options: 0)
    try data.write(to: url)
  }
  catch
  {
    print("❌ xcschememanagement.plist \(error.localizedDescription)")
  }
}

/// xcode opens a package on its -Package scheme unless the workspace state names another
/// a workspace xcode already opened keeps the scheme its user picked
func selectScheme()
{
  let folder = xcode.appendingPathComponent("package.xcworkspace/xcuserdata/\(user).xcuserdatad")
  let url = folder.appendingPathComponent("UserInterfaceState.xcuserstate")
  guard !FileManager.default.fileExists(atPath: url.path) else { return }

  /// the smallest keyed archive xcode reads, State then IDEWorkspaceDocument then ActiveScheme
  func reference(_ index: Int) -> String
  {
    "<dict><key>CF$UID</key><integer>\(index)</integer></dict>"
  }

  func dictionary(keys: [Int],
                  objects: [Int]) -> String
  {
    """
    <dict>
    <key>NS.keys</key><array>\(keys.map(reference).joined())</array>
    <key>NS.objects</key><array>\(objects.map(reference).joined())</array>
    <key>$class</key>\(reference(10))
    </dict>
    """
  }

  let objects = [
    "<string>$null</string>",
    dictionary(keys: [2], objects: [3]),
    "<string>IDEWorkspaceDocument</string>",
    dictionary(keys: [4], objects: [5]),
    "<string>ActiveScheme</string>",
    dictionary(keys: [6, 7], objects: [8, 9]),
    "<string>IDENameString</string>",
    "<string>IDEContainerPathString</string>",
    "<string>\(defaultApp)</string>",
    "<string>\(package)</string>",
    "<dict><key>$classname</key><string>NSMutableDictionary</string><key>$classes</key><array><string>NSMutableDictionary</string><string>NSDictionary</string><string>NSObject</string></array></dict>",
  ]
  let archive = """
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
    <key>$archiver</key><string>NSKeyedArchiver</string>
    <key>$version</key><integer>100000</integer>
    <key>$top</key><dict><key>State</key>\(reference(1))</dict>
    <key>$objects</key><array>
    \(objects.joined(separator: "\n"))
    </array>
    </dict>
    </plist>

    """

  do
  {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try archive.write(to: url,
                      atomically: true,
                      encoding: .utf8)
    print("✅ \(defaultApp) is the scheme xcode opens with")
  }
  catch
  {
    print("❌ UserInterfaceState.xcuserstate \(error.localizedDescription)")
  }
}

for app in apps
{
  patch(app)
}

packageScheme()
orderSchemes()
selectScheme()
