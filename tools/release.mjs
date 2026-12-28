// RemoteView(관제용) 새 버전을 묶고 서명한다. 올리지는 않는다.
// 사용: node tools/release.mjs <서명 키> <결과 폴더> <주소> "<바뀐 점>" [프로그램 폴더]
import { createHash, createPrivateKey, sign } from 'crypto';
import { zstdCompressSync, constants } from 'zlib';
import fs from 'fs';
import path from 'path';

const [keyFile, outDir, url, notes = '', app = 'dist/RemoteView'] = process.argv.slice(2);
if (!url?.endsWith('/')) throw new Error('주소는 / 로 끝나야 합니다');
const sha = (b) => createHash('sha256').update(b).digest('hex');

if (fs.existsSync(path.join(app, 'game-pc.mode'))) throw new Error('임대 PC용 폴더입니다');

// 날짜 + 그날의 차례. 항상 이전보다 커야 업데이트로 인식된다.
const infoFile = path.join(app, 'update.json');
const prev = fs.existsSync(infoFile) ? JSON.parse(fs.readFileSync(infoFile, 'utf8')).build : 0;
const d = new Date();
const today = (d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate()) * 100 + 1;
const build = Math.max(today, prev + 1);

// 프로그램에 필요한 파일만 넣는다. 모르는 파일이 섞이면 멈춘다.
const allowed = /^(RemoteView\.exe|사용법\.md|[\w]+\.dll|data\/.+)$/;
const skip = /(\.old|\.rvold)$|^\.rvupdate\/|^update\.json$/;
const names = fs.readdirSync(app, { recursive: true, withFileTypes: true })
  .filter((e) => e.isFile())
  .map((e) => path.relative(app, path.join(e.parentPath, e.name)).replaceAll('\\', '/'))
  .filter((n) => !skip.test(n))
  .sort();
for (const n of names) if (!allowed.test(n)) throw new Error('예상하지 못한 파일: ' + n);
for (const n of ['RemoteView.exe', 'librustdesk.dll', 'data/app.so'])
  if (!names.includes(n)) throw new Error('빠진 파일: ' + n);

const info = Buffer.from(JSON.stringify({ build, url }));
const blobs = [...names.map((n) => [n, fs.readFileSync(path.join(app, n))]), ['update.json', info]];
const pkg = zstdCompressSync(Buffer.concat(blobs.map((b) => b[1])),
  { params: { [constants.ZSTD_c_compressionLevel]: 12 } });
const manifest = JSON.stringify({
  build, notes, package: `RemoteView-${build}.pkg`, size: pkg.length, sha256: sha(pkg),
  files: blobs.map(([p, b]) => ({ path: p, size: b.length, sha256: sha(b) })),
});
const key = createPrivateKey(fs.readFileSync(keyFile));
const sig = sign(null, Buffer.from('RemoteView-update-v1\n' + manifest), key).toString('base64');

fs.mkdirSync(outDir, { recursive: true });
fs.writeFileSync(path.join(outDir, `RemoteView-${build}.pkg`), pkg);
fs.writeFileSync(path.join(outDir, 'latest.json'), JSON.stringify({ manifest, sig }));
fs.writeFileSync(infoFile, info);
console.log(`버전 ${build}, 파일 ${blobs.length}개, ${(pkg.length / 1048576).toFixed(1)}MB → ${outDir}`);
