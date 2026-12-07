#!/usr/bin/env node
/**
 * audit-net Phase 4 Benchmark (Cross-Platform Equivalent of macOS `networkQuality -v`)
 *
 * Strictly sequential measurement to prevent load pollution:
 *   1. Idle Latency (HTTP keep-alive + ICMP to 1.1.1.1)
 *   2. Single-Stream Downlink (detects TCP RWIN / Auto-Tuning BDP bottlenecks)
 *   3. Multi-Stream Downlink + Loaded Latency & Responsiveness (RPM)
 *   4. Multi-Stream Uplink + Loaded Latency & Responsiveness (RPM)
 *   5. Encrypted DNS-over-HTTPS (DoH) Uncached Probe
 *
 * Zero external dependencies — requires Node.js 18+.
 *
 * Usage:
 *   node net_bench.mjs [--streams 4] [--duration 10] [--single-duration 6] [--json]
 */

import https from 'node:https';
import { performance } from 'node:perf_hooks';
import { execFile } from 'node:child_process';
import os from 'node:os';

const DOWN_URL = 'https://speed.cloudflare.com/__down?bytes=25000000';
const PROBE_URL = 'https://speed.cloudflare.com/__down?bytes=0';
const UP_URL = 'https://speed.cloudflare.com/__up';

function parseArgs(argv) {
  const opts = {
    streams: 4,
    durationSec: 10,
    singleDurationSec: 6,
    pingTarget: '1.1.1.1',
    jsonOnly: false,
    skipDoH: false,
  };
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === '--streams' && argv[i + 1]) opts.streams = Math.max(1, Number(argv[++i]) || 4);
    else if (arg === '--duration' && argv[i + 1]) opts.durationSec = Math.max(3, Number(argv[++i]) || 10);
    else if (arg === '--single-duration' && argv[i + 1]) opts.singleDurationSec = Math.max(2, Number(argv[++i]) || 6);
    else if (arg === '--ping-target' && argv[i + 1]) opts.pingTarget = argv[++i];
    else if (arg === '--json') opts.jsonOnly = true;
    else if (arg === '--skip-doh') opts.skipDoH = true;
    else if (arg === '--help' || arg === '-h') {
      console.log(`Usage: node net_bench.mjs [options]
  --streams <n>           Concurrent streams for DL/UL load (default: 4)
  --duration <sec>        Duration per DL/UL load phase in seconds (default: 10)
  --single-duration <sec> Duration for 1-stream BDP check in seconds (default: 6)
  --ping-target <ip>      ICMP target during idle/load probes (default: 1.1.1.1)
  --skip-doh              Skip Cloudflare DoH uncached probe
  --json                  Print final JSON report only`);
      process.exit(0);
    }
  }
  return opts;
}

const probeAgent = new https.Agent({ keepAlive: true, maxSockets: 2 });

function sleep(ms) {
  return new Promise((r) => setTimeout(r, ms));
}

function stats(arr) {
  if (!arr.length) {
    return { count: 0, min: null, median: null, avg: null, p95: null, max: null };
  }
  const s = [...arr].sort((a, b) => a - b);
  const sum = s.reduce((a, b) => a + b, 0);
  const mid = Math.floor(s.length / 2);
  const median = s.length % 2 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
  const p95Idx = Math.min(s.length - 1, Math.floor(s.length * 0.95));
  return {
    count: s.length,
    min: +s[0].toFixed(1),
    median: +median.toFixed(1),
    avg: +(sum / s.length).toFixed(1),
    p95: +s[p95Idx].toFixed(1),
    max: +s[s.length - 1].toFixed(1),
  };
}

function httpProbe(timeoutMs = 5000) {
  return new Promise((resolve) => {
    const t0 = performance.now();
    const req = https.get(PROBE_URL, { agent: probeAgent, timeout: timeoutMs }, (res) => {
      res.on('data', () => {});
      res.on('end', () => resolve(performance.now() - t0));
    });
    req.on('timeout', () => {
      req.destroy();
      resolve(null);
    });
    req.on('error', () => resolve(null));
  });
}

function icmpPingOnce(host = '1.1.1.1') {
  return new Promise((resolve) => {
    const isWin = os.platform() === 'win32';
    const cmd = isWin ? 'ping.exe' : 'ping';
    const args = isWin
      ? ['-n', '1', '-w', '2000', host]
      : os.platform() === 'darwin'
        ? ['-c', '1', '-W', '2000', host]
        : ['-c', '1', '-W', '2', host];

    execFile(cmd, args, { windowsHide: true, timeout: 3000 }, (err, stdout) => {
      if (err || !stdout) return resolve(null);
      const m = stdout.match(/time[=<]\s*([\d.]+)\s*ms/i);
      if (m) return resolve(Number(m[1]));
      resolve(null);
    });
  });
}

async function measureIdle(pingTarget) {
  // Warm TLS/TCP keep-alive session before sampling
  await httpProbe();
  const httpSamples = [];
  for (let i = 0; i < 10; i++) {
    const ms = await httpProbe();
    if (ms !== null) httpSamples.push(ms);
    await sleep(150);
  }
  const icmpSamples = [];
  for (let i = 0; i < 10; i++) {
    const ms = await icmpPingOnce(pingTarget);
    if (ms !== null) icmpSamples.push(ms);
    await sleep(150);
  }
  return {
    http: stats(httpSamples),
    icmp: stats(icmpSamples),
    icmpLossPct: +(((10 - icmpSamples.length) / 10) * 100).toFixed(1),
  };
}

async function measureDownload(streams, durationMs, pingTarget, withProbes = true) {
  const agent = new https.Agent({ keepAlive: true, maxSockets: streams + 2 });
  let totalBytes = 0;
  let running = true;
  const activeReqs = new Set();
  const httpSamples = [];
  const icmpSamples = [];

  const startTime = performance.now();
  const endTime = startTime + durationMs;

  function spawnWorker() {
    return new Promise((resolve) => {
      function next() {
        if (!running || performance.now() >= endTime) return resolve();
        const req = https.get(DOWN_URL, { agent, timeout: 10000 }, (res) => {
          res.on('data', (chunk) => {
            if (running) totalBytes += chunk.length;
          });
          res.on('end', () => {
            activeReqs.delete(req);
            next();
          });
          res.on('error', () => {
            activeReqs.delete(req);
            next();
          });
        });
        activeReqs.add(req);
        req.on('timeout', () => {
          req.destroy();
          activeReqs.delete(req);
          next();
        });
        req.on('error', () => {
          activeReqs.delete(req);
          if (running) setTimeout(next, 100);
          else resolve();
        });
      }
      next();
    });
  }

  async function runHttpProbes() {
    await sleep(1000);
    while (running && performance.now() < endTime - 500) {
      const ms = await httpProbe(4000);
      if (ms !== null && running) httpSamples.push(ms);
      await sleep(250);
    }
  }

  async function runIcmpProbes() {
    await sleep(1000);
    while (running && performance.now() < endTime - 500) {
      const ms = await icmpPingOnce(pingTarget);
      if (ms !== null && running) icmpSamples.push(ms);
      await sleep(500);
    }
  }

  const workers = Array.from({ length: streams }, () => spawnWorker());
  const probes = withProbes ? [runHttpProbes(), runIcmpProbes()] : [];

  await sleep(durationMs);
  running = false;
  const elapsedSec = (performance.now() - startTime) / 1000;
  for (const r of activeReqs) {
    try {
      r.destroy();
    } catch {}
  }
  await Promise.allSettled([...workers, ...probes]);
  agent.destroy();

  const mbps = +((totalBytes * 8) / (elapsedSec * 1_000_000)).toFixed(2);
  const httpLoaded = stats(httpSamples);
  const icmpLoaded = stats(icmpSamples);
  const rpm = httpLoaded.avg ? Math.round(60000 / httpLoaded.avg) : null;
  return {
    streams,
    mbps,
    totalMB: +(totalBytes / 1_000_000).toFixed(2),
    elapsedSec: +elapsedSec.toFixed(2),
    httpLoaded,
    icmpLoaded,
    rpm,
  };
}

async function measureUpload(streams, durationMs, pingTarget) {
  const agent = new https.Agent({ keepAlive: true, maxSockets: streams + 2 });
  const payload = Buffer.alloc(256 * 1024, 0x61); // 256 KB per POST to avoid tail undercounting
  let totalBytes = 0;
  let running = true;
  const activeReqs = new Set();
  const httpSamples = [];
  const icmpSamples = [];

  const startTime = performance.now();
  const endTime = startTime + durationMs;

  function spawnWorker() {
    return new Promise((resolve) => {
      function next() {
        if (!running || performance.now() >= endTime) return resolve();
        const url = new URL(UP_URL);
        const req = https.request(
          {
            hostname: url.hostname,
            path: url.pathname,
            method: 'POST',
            agent,
            timeout: 10000,
            headers: {
              'Content-Type': 'application/octet-stream',
              'Content-Length': payload.length,
            },
          },
          (res) => {
            res.on('data', () => {});
            res.on('end', () => {
              if (running) totalBytes += payload.length;
              activeReqs.delete(req);
              next();
            });
            res.on('error', () => {
              activeReqs.delete(req);
              next();
            });
          }
        );
        activeReqs.add(req);
        req.on('timeout', () => {
          req.destroy();
          activeReqs.delete(req);
          next();
        });
        req.on('error', () => {
          activeReqs.delete(req);
          if (running) setTimeout(next, 100);
          else resolve();
        });
        req.end(payload);
      }
      next();
    });
  }

  async function runHttpProbes() {
    await sleep(1000);
    while (running && performance.now() < endTime - 500) {
      const ms = await httpProbe(4000);
      if (ms !== null && running) httpSamples.push(ms);
      await sleep(250);
    }
  }

  async function runIcmpProbes() {
    await sleep(1000);
    while (running && performance.now() < endTime - 500) {
      const ms = await icmpPingOnce(pingTarget);
      if (ms !== null && running) icmpSamples.push(ms);
      await sleep(500);
    }
  }

  const workers = Array.from({ length: streams }, () => spawnWorker());
  const probes = [runHttpProbes(), runIcmpProbes()];

  await sleep(durationMs);
  running = false;
  const elapsedSec = (performance.now() - startTime) / 1000;
  for (const r of activeReqs) {
    try {
      r.destroy();
    } catch {}
  }
  await Promise.allSettled([...workers, ...probes]);
  agent.destroy();

  const mbps = +((totalBytes * 8) / (elapsedSec * 1_000_000)).toFixed(2);
  const httpLoaded = stats(httpSamples);
  const icmpLoaded = stats(icmpSamples);
  const rpm = httpLoaded.avg ? Math.round(60000 / httpLoaded.avg) : null;
  return {
    streams,
    mbps,
    totalMB: +(totalBytes / 1_000_000).toFixed(2),
    elapsedSec: +elapsedSec.toFixed(2),
    httpLoaded,
    icmpLoaded,
    rpm,
  };
}

async function measureDoH() {
  const samples = [];
  for (let i = 0; i < 4; i++) {
    const q = `auditnet-${Math.random().toString(36).slice(2, 10)}.github.io`;
    const t0 = performance.now();
    await new Promise((resolve) => {
      const req = https.get(
        `https://1.1.1.1/dns-query?name=${q}&type=A`,
        { headers: { accept: 'application/dns-json' }, timeout: 4000 },
        (res) => {
          res.on('data', () => {});
          res.on('end', () => {
            samples.push(performance.now() - t0);
            resolve();
          });
        }
      );
      req.on('error', () => resolve());
      req.on('timeout', () => {
        req.destroy();
        resolve();
      });
    });
    await sleep(150);
  }
  return stats(samples);
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  const log = (...args) => {
    if (!opts.jsonOnly) console.log(...args);
  };

  log('Phase 1/5: Measuring idle latency (HTTP + ICMP)...');
  const idle = await measureIdle(opts.pingTarget);
  log('IDLE:', JSON.stringify(idle));

  await sleep(1500);
  log(`Phase 2/5: Measuring 1-stream downlink (${opts.singleDurationSec}s, BDP/RWIN check)...`);
  const dl1 = await measureDownload(1, opts.singleDurationSec * 1000, opts.pingTarget, false);
  log('DL_1STREAM:', JSON.stringify(dl1));

  await sleep(2000);
  log(`Phase 3/5: Measuring ${opts.streams}-stream downlink + loaded latency (${opts.durationSec}s)...`);
  const dlMulti = await measureDownload(opts.streams, opts.durationSec * 1000, opts.pingTarget, true);
  log('DL_MULTI:', JSON.stringify(dlMulti));

  await sleep(2500);
  log(`Phase 4/5: Measuring ${opts.streams}-stream uplink + loaded latency (${opts.durationSec}s)...`);
  const ulMulti = await measureUpload(opts.streams, opts.durationSec * 1000, opts.pingTarget);
  log('UL_MULTI:', JSON.stringify(ulMulti));

  let doh = null;
  if (!opts.skipDoH) {
    await sleep(2000);
    log('Phase 5/5: Measuring Cloudflare DoH uncached (4 queries)...');
    doh = await measureDoH();
    log('DOH_1111:', JSON.stringify(doh));
  }

  probeAgent.destroy();

  const summary = {
    timestamp: new Date().toISOString(),
    platform: `${os.platform()} ${os.release()}`,
    config: opts,
    idle,
    dl1Stream: dl1,
    dlMultiStream: dlMulti,
    ulMultiStream: ulMulti,
    doh1111: doh,
  };

  if (opts.jsonOnly) {
    console.log(JSON.stringify(summary, null, 2));
  } else {
    console.log('\n=== SUMMARY ===');
    console.log(
      `Idle Latency : HTTP median ${idle.http.median} ms (avg ${idle.http.avg} ms) | ICMP avg ${idle.icmp.avg} ms (${idle.icmpLossPct}% loss)`
    );
    console.log(
      `Downlink     : 1-stream ${dl1.mbps} Mbps | ${opts.streams}-stream ${dlMulti.mbps} Mbps | Loaded HTTP avg ${dlMulti.httpLoaded.avg} ms (max ${dlMulti.httpLoaded.max} ms) | ${dlMulti.rpm} RPM`
    );
    console.log(
      `Uplink       : ${opts.streams}-stream ${ulMulti.mbps} Mbps | Loaded HTTP avg ${ulMulti.httpLoaded.avg} ms (max ${ulMulti.httpLoaded.max} ms) | ${ulMulti.rpm} RPM`
    );
    if (doh) {
      console.log(`DoH (1.1.1.1): median ${doh.median} ms (min ${doh.min} ms / max ${doh.max} ms)`);
    }
  }
}

main().catch((err) => {
  console.error('Benchmark failed:', err);
  process.exit(1);
});
