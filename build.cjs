const fs = require("node:fs");
const { execFileSync } = require("node:child_process");
const path = require("node:path");
const os = require("node:os");

const [archive, suppliedIdentity] = process.argv.slice(2);
if (!archive) throw Error("Usage: build.cjs <T3 app.asar> [version/build/file-identity]");
const info = path.join(path.dirname(archive), "../Info.plist");
const appPackage = JSON.parse(
  fs.readFileSync(path.join(archive, "package.json")),
);
const version = appPackage.version;
const archiveStat = fs.statSync(archive);
const expectedBuild = process.platform === "win32"
  ? appPackage.buildVersion || appPackage.build?.buildVersion || version
  : suppliedIdentity?.split("/")[1];
const expectedFileIdentity = process.platform === "win32"
  ? `${archiveStat.size}:${archiveStat.mtimeMs}`
  : suppliedIdentity?.split("/")[2];
function checkSource() {
  if (process.platform === "win32") {
    const currentPackage = JSON.parse(
      fs.readFileSync(path.join(archive, "package.json")),
    );
    const currentStat = fs.statSync(archive);
    const currentBuild = currentPackage.buildVersion ||
      currentPackage.build?.buildVersion || currentPackage.version;
    if (
      currentPackage.version !== version ||
      currentBuild !== expectedBuild ||
      `${currentStat.size}:${currentStat.mtimeMs}` !== expectedFileIdentity
    ) {
      throw Error(
        "T3 Code changed during the build. Retry after installation finishes.",
      );
    }
    return;
  }

  const read = (tool, args) =>
    execFileSync(tool, args, { encoding: "utf8" }).trim();
  const field = (name) =>
    read("/usr/bin/plutil", ["-extract", name, "raw", "-o", "-", info]);
  if (
    field("CFBundleShortVersionString") !== version ||
    field("CFBundleVersion") !== expectedBuild ||
    read("/usr/bin/stat", ["-f", "%d:%i:%z:%m", archive]) !==
      expectedFileIdentity
  ) {
    throw Error(
      "T3 Code changed during the build. Retry after installation finishes.",
    );
  }
}
if (process.platform !== "win32" &&
    (suppliedIdentity?.split("/")[0] !== version || !expectedBuild || !expectedFileIdentity))
  throw Error("Inconsistent T3 desktop and client versions");
const client = path.join(archive, "apps/server/dist/client");
const root = path.join(os.homedir(), ".t3", "frontends");
const target = path.join(root, "t3-fleet");
const marker = ".t3-fleet-build";
const html = fs.readFileSync(path.join(client, "index.html"), "utf8");
if (!html.includes("</head>") || !html.includes('id="root"'))
  throw Error("Unexpected T3 client layout");
if (fs.existsSync(target) && !fs.existsSync(path.join(target, marker))) {
  throw Error("Refusing to replace an unknown folder at " + target);
}

// Reading through Electron's fs keeps the installed app intact, including its signature.
function copyAssets(from, to) {
  for (const name of fs.readdirSync(from)) {
    const src = path.join(from, name);
    const dst = path.join(to, name);
    if (fs.statSync(src).isDirectory()) {
      fs.mkdirSync(dst);
      copyAssets(src, dst);
    } else if (src !== path.join(client, "index.html")) {
      fs.writeFileSync(dst, fs.readFileSync(src));
    }
  }
}

fs.mkdirSync(root, { recursive: true, mode: 0o700 });
const stage = fs.mkdtempSync(path.join(root, ".fleet-"));
const previous = stage + "-previous";
try {
  copyAssets(client, stage);
  const revision = Date.now().toString(36);
  // The release this checkout is, as the installer of that release names it.
  let fleetVersion = "";
  try {
    fleetVersion =
      fs
        .readFileSync(path.join(__dirname, "install.sh"), "utf8")
        .match(/^version=\$\{FLEET_VERSION:-(v[\w.-]+)\}$/m)?.[1] || "";
  } catch {}
  const { chatFiles, importMap, entry, revisedEntry, revisedMain } = require("./bridge.cjs")(
    stage,
    revision,
    html,
    fleetVersion,
  );
  // Every local module Fleet imports. The check below fails the build if an
  // import is missing here, instead of shipping a frontend that can't load.
  const modules = [
    "inlineChat",
    "drawing",
    "rough",
    "graph",
    "canvas",
    "panels",
    "resources",
    "usage",
    "screens",
    "shell",
    "update",
    "lod",
    "theme",
    "worktree",
  ];
  for (const id of ["fleet", ...modules]) {
    const code = fs.readFileSync(path.join(__dirname, id + ".js"), "utf8");
    for (const [, dep] of code.matchAll(/from "\.\/([\w-]+)\.js"/g))
      if (!modules.includes(dep))
        throw Error(id + ".js imports ./" + dep + ".js, which the build omits");
  }
  const local = new RegExp('"\\./(' + modules.join("|") + ')\\.js"', "g");
  for (const [file, name] of [
    ["fleet.js", "board-" + revision + ".js"],
    ["fleet.css", "board-" + revision + ".css"],
    ...modules.map((id) => [
      id + ".js",
      id + "-" + revision + ".js",
    ]),
  ]) {
    const content = fs.readFileSync(path.join(__dirname, file), "utf8");
    fs.writeFileSync(
      path.join(stage, name),
      content.replace(local, '"./$1-' + revision + '.js"'),
    );
  }
  if (!html.includes("<head>")) throw Error("T3 index.html has no <head> for the import map");
  fs.writeFileSync(path.join(stage, marker), version + "\n");
  fs.writeFileSync(
    path.join(stage, "index.html"),
    html
      .replaceAll(entry, revisedEntry)
      // Before any module or modulepreload, so every import resolves through it.
      .replace(
        /<head>/,
        `<head>\n    <script type="importmap">${importMap}</script>`,
      )
      .replace(
      "</head>",
      `
    <link rel="stylesheet" href="/board-${revision}.css">
  </head>`,
    ),
  );
  // Check generated modules without running the app, loading a user session or opening a window.
  for (const name of [
    "assets/" + revisedEntry,
    "assets/" + revisedMain,
    ...chatFiles.map((name) => "assets/" + name),
    "board-" + revision + ".js",
    ...modules.map((id) => id + "-" + revision + ".js"),
  ]) {
    execFileSync(process.execPath, ["--input-type=module", "--check"], {
      input: fs.readFileSync(path.join(stage, name)),
      stdio: ["pipe", "ignore", "inherit"],
    });
  }
  checkSource();
  // Publish only the finished build. T3 watches the selected directory for changes.
  if (fs.existsSync(target)) fs.renameSync(target, previous);
  try {
    fs.renameSync(stage, target);
  } catch (error) {
    if (fs.existsSync(previous)) fs.renameSync(previous, target);
    throw error;
  }
  if (fs.existsSync(previous)) fs.rmSync(previous, { recursive: true });
  console.log("T3 Code " + version + " with Fleet\n" + target);
} finally {
  if (fs.existsSync(stage)) fs.rmSync(stage, { recursive: true });
}
