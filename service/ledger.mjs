// A reservation is committed before a provider call. All relays using this file share its limits.
import { DatabaseSync } from 'node:sqlite';
import { createHash, randomBytes } from 'node:crypto';
import { isAbsolute } from 'node:path';

export const digest = value => createHash('sha256').update(value).digest('hex');
export function positiveInteger(value, name) {
  const number = Number(value);
  if (!Number.isSafeInteger(number) || number < 1) throw Error('Set a positive whole number for ' + name);
  return number;
}
export function fundedSettings(env) {
  if (!env.NOESIS_LEDGER || !isAbsolute(env.NOESIS_LEDGER)) throw Error('Set NOESIS_LEDGER to an absolute persistent database path.');
  const get = name => positiveInteger(env[name], name);
  return { file: env.NOESIS_LEDGER, dailyLimit: get('NOESIS_TESTER_DAILY_CALLS'),
    testerCents: get('NOESIS_TESTER_CAP_CENTS'), pilotCents: get('NOESIS_PILOT_CAP_CENTS'),
    cost: { tutor: get('NOESIS_TURN_RESERVE_CENTS'), speech: get('NOESIS_SPEECH_RESERVE_CENTS') } };
}
export class PilotLedger {
  constructor(file) {
    this.db = new DatabaseSync(file);
    this.db.exec(`
      PRAGMA busy_timeout=4000; PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL;
      CREATE TABLE IF NOT EXISTS testers (hash TEXT PRIMARY KEY, active INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS reservations (
        hash TEXT NOT NULL, day TEXT NOT NULL, calls INTEGER NOT NULL, cents INTEGER NOT NULL,
        PRIMARY KEY(hash,day)
      );
    `);
  }
  close() { this.db.close(); }
  issue() {
    const token = randomBytes(32).toString('base64url');
    this.db.prepare('INSERT INTO testers(hash,active) VALUES(?,1)').run(digest(token));
    return token;
  }
  revoke(key) {
    this.db.prepare('INSERT INTO testers(hash,active) VALUES(?,0) ON CONFLICT(hash) DO UPDATE SET active=0').run(key);
  }
  authorized(key, legacy) {
    const row = this.db.prepare('SELECT active FROM testers WHERE hash=?').get(key);
    return row ? row.active === 1 : legacy.has(key);
  }
  reserve(key, route, limits, legacy, now = new Date()) {
    const day = now.toISOString().slice(0,10), cents = limits.cost[route];
    this.db.exec('BEGIN IMMEDIATE');
    try {
      if (!this.authorized(key, legacy)) throw Object.assign(Error('Revoked'), {status:401});
      const daily = this.db.prepare('SELECT calls FROM reservations WHERE hash=? AND day=?').get(key,day);
      const tester = this.db.prepare('SELECT COALESCE(SUM(cents),0) AS cents FROM reservations WHERE hash=?').get(key);
      const pilot = this.db.prepare('SELECT COALESCE(SUM(cents),0) AS cents FROM reservations').get();
      if ((daily?.calls ?? 0) >= limits.dailyLimit || tester.cents + cents > limits.testerCents ||
          pilot.cents + cents > limits.pilotCents) throw Object.assign(Error('Quota reached'), {status:429});
      this.db.prepare(`INSERT INTO reservations VALUES(?,?,1,?)
        ON CONFLICT(hash,day) DO UPDATE SET calls=calls+1,cents=cents+excluded.cents`).run(key,day,cents);
      this.db.exec('COMMIT');
    } catch (error) { this.db.exec('ROLLBACK'); throw error; }
  }
}
