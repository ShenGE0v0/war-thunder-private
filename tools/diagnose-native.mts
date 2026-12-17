// 诊断：在未适配的客户端上穷举失败 native 站点，不写入任何文件。
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { PeImage, chooseVariant, findSite, PatchError } from '../upstream/WT-Offline-official/packages/exepatch/src/index.ts';
import { loadNativeModules } from '../upstream/WT-Offline-official/packages/patcher/src/native/native-definition.ts';

const exe = process.argv[2];
if (!exe) { console.error('usage: node tools/diagnose-native.mts <aces.exe>'); process.exit(2); }
const image = new PeImage(readFileSync(exe));
const patchesDir = process.argv[3] ?? fileURLToPath(new URL('../upstream/WT-Offline-official/patches/native', import.meta.url));
const modules = loadNativeModules(patchesDir);
let totalSites = 0; let okSites = 0;
const located = new Map();
for (const module of modules) {
  console.log(`MODULE ${module.module}`);
  for (const site of module.sites) {
    totalSites++;
    const context = { sites: new Map(located) };
    try {
      const chosen = chooseVariant(site.variants, (variant) => findSite(image, variant.locate, context));
      located.set(site.name, chosen.value.rva);
      okSites++;
      console.log(`  OK       ${site.name} @ 0x${chosen.value.rva.toString(16)} captures=${JSON.stringify([...chosen.value.captures])}`);
    } catch (error) {
      if (error instanceof PatchError) console.log(`  MISSING  ${site.name}: ${error.message}`);
      else throw error;
    }
  }
}
console.log(`SUMMARY sites=${totalSites} ok=${okSites} missing=${totalSites-okSites}`);
