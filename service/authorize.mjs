import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {PilotLedger, digest} from './ledger.mjs';
const [command, first, second] = process.argv.slice(2);
if (!process.env.NOESIS_LEDGER || !path.isAbsolute(process.env.NOESIS_LEDGER)) throw Error('Set NOESIS_LEDGER to the relay database path.');
process.umask(0o077);
const ledger = new PilotLedger(process.env.NOESIS_LEDGER);
try {
  if (command === 'issue' && first && second) {
    const endpoint = new URL(first);
    if (endpoint.protocol !== 'https:' || endpoint.username || endpoint.password || endpoint.search || endpoint.hash)
      throw Error('Enter the HTTPS relay URL.');
    const dir = fs.realpathSync(path.dirname(path.resolve(second)));
    const repo = fs.realpathSync(fileURLToPath(new URL('../',import.meta.url)));
    const destination = path.join(dir,path.basename(second));
    if (destination.startsWith(repo+path.sep)) throw Error('Save the private invite outside the source checkout.');
    const token = ledger.issue();
    try {
      fs.writeFileSync(destination, JSON.stringify({endpoint:endpoint.href,token})+'\n', {flag:'wx',mode:0o600});
    } catch (error) { ledger.revoke(digest(token)); throw error; }
    console.log('Private enrollment saved. Revocation ID: '+digest(token));
  } else if (command === 'revoke' && /^[a-f0-9]{64}$/.test(first)) {
    ledger.revoke(first);
    console.log('Access revoked.');
  } else throw Error('Use: issue HTTPS_URL PRIVATE_OUTPUT.json | revoke REVOCATION_ID');
} finally { ledger.close(); }
