import Foundation

// make universe opens the screen, make bundle and make run call prepare and link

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

let operations = Operations(workspace: workspace)
let universe = workspace.load()

switch CommandLine.arguments.dropFirst().first
{
  case nil, "ui":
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
    exit(operations.syncAll(universe) ? 0 : 1)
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
