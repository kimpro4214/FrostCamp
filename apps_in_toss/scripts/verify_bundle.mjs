import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);
const AIT_ROOT = path.resolve(__dirname, '..');
const REPO_ROOT = path.resolve(AIT_ROOT, '..');
const DIST_DIR = path.join(AIT_ROOT, 'dist');
const AIT_FILE = path.join(AIT_ROOT, 'frost-camp.ait');

const MAX_UNCOMPRESSED_MB = 100;

function walkFiles(dir, rootDir = dir, out = []) {
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      walkFiles(full, rootDir, out);
    } else {
      out.push({
        full,
        rel: path.relative(rootDir, full).replace(/\\/g, '/'),
        size: fs.statSync(full).size,
      });
    }
  }
  return out;
}

function mb(bytes) {
  return (bytes / (1024 * 1024)).toFixed(2);
}

let failed = false;
const check = (ok, label, detail = '') => {
  const icon = ok ? 'PASS' : 'FAIL';
  console.log(`[${icon}] ${label}${detail ? ` — ${detail}` : ''}`);
  if (!ok) failed = true;
};

console.log('=== Apps in Toss Bundle Audit ===');

// 1. Check dist/ contents
check(fs.existsSync(DIST_DIR), 'dist/ directory exists');
const distFiles = fs.existsSync(DIST_DIR) ? walkFiles(DIST_DIR) : [];
const distTotalBytes = distFiles.reduce((acc, f) => acc + f.size, 0);
const fileMap = new Map(distFiles.map((f) => [f.rel, f.size]));

check(fileMap.has('index.html'), 'dist/index.html present');
check(fileMap.has('game/godot-manifest.json'), 'dist/game/godot-manifest.json present');
check(fileMap.has('game/index.js'), 'dist/game/index.js present');
check(fileMap.has('game/index.wasm'), 'dist/game/index.wasm present');
check(fileMap.has('game/index.pck'), 'dist/game/index.pck present');
check(
  !distFiles.some((f) => f.rel.includes('tests') || f.rel.includes('bot')),
  'dist/ excludes test & bot files',
);
check(
  distTotalBytes <= MAX_UNCOMPRESSED_MB * 1024 * 1024,
  `Uncompressed webBundleDir <= ${MAX_UNCOMPRESSED_MB} MB`,
  `${mb(distTotalBytes)} MB (${distFiles.length} files)`,
);

// 2. Verify godot-manifest.json byte sizes match actual files
if (fileMap.has('game/godot-manifest.json')) {
  const manifest = JSON.parse(fs.readFileSync(path.join(DIST_DIR, 'game', 'godot-manifest.json'), 'utf8'));
  const expectedWasm = manifest.fileSizes?.['./game/index.wasm'];
  const expectedPck = manifest.fileSizes?.['./game/index.pck'];
  check(
    expectedWasm === fileMap.get('game/index.wasm') && expectedPck === fileMap.get('game/index.pck'),
    'godot-manifest.json fileSizes match exported binaries',
    `wasm=${mb(expectedWasm)}MB, pck=${mb(expectedPck)}MB`,
  );
  check(manifest.threads === false, 'Godot Web build is single-threaded (no SharedArrayBuffer dependency)');
}

// 3. Check official .ait v3 artifact header (AITBUNDL magic) & size
check(
  fs.existsSync(AIT_FILE),
  'frost-camp.ait artifact exists',
  fs.existsSync(AIT_FILE) ? `${mb(fs.statSync(AIT_FILE).size)} MB` : 'missing',
);

if (fs.existsSync(AIT_FILE)) {
  const aitSize = fs.statSync(AIT_FILE).size;
  const header = fs.readFileSync(AIT_FILE).subarray(0, 12);
  const magic = header.subarray(0, 8).toString('ascii');
  const version = header.readUInt32BE(8);
  check(
    magic === 'AITBUNDL' && version >= 1,
    'frost-camp.ait has valid official AITBUNDL header',
    `magic=${magic}, formatVersion=${version}`,
  );
  check(
    aitSize > 10 * 1024 * 1024 && aitSize < MAX_UNCOMPRESSED_MB * 1024 * 1024,
    'frost-camp.ait compressed bundle size is healthy',
    `${mb(aitSize)} MB`,
  );
}

// 4. Check original Godot project files remain completely unmodified in git
const gitOut = execFileSync('git', ['-C', REPO_ROOT, 'status', '--porcelain'], { encoding: 'utf8' });
const modifiedOriginals = gitOut
  .split(/\r?\n/)
  .map((line) => line.trim())
  .filter(Boolean)
  .filter((line) => {
    const filePath = line.slice(3);
    if (filePath.startsWith('apps_in_toss/')) return false;
    return (
      filePath === 'project.godot' ||
      filePath === 'export_presets.cfg' ||
      filePath === 'default_bus_layout.tres' ||
      filePath.endsWith('.gd') ||
      filePath.endsWith('.tscn') ||
      filePath.endsWith('.json')
    );
  });

check(
  modifiedOriginals.length === 0,
  'Original Godot source/config/data files untouched',
  modifiedOriginals.length === 0 ? '0 original code/config files modified' : modifiedOriginals.join(', '),
);

console.log('\nLargest files in dist/:');
for (const f of [...distFiles].sort((a, b) => b.size - a.size).slice(0, 8)) {
  console.log(`  ${mb(f.size).padStart(7)} MB  ${f.rel}`);
}

if (failed) {
  console.error('\nAudit FAILED.');
  process.exit(1);
}
console.log('\nAll Apps in Toss bundle checks PASSED.');
