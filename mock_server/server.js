/**
 * TEKNOFEST Tarım Teknolojileri - Akıllı Yeraltı Suyu İzleme
 * Sahte REST API + WebSocket Telemetri Sunucusu (Saf Node.js - bağımlılık gerektirmez)
 *
 * Çalıştırma:
 *   node mock_server/server.js
 *
 * Uç Noktalar:
 *   GET  http://127.0.0.1:8085/api/health
 *   GET  http://127.0.0.1:8085/api/wells
 *   POST http://127.0.0.1:8085/api/wells/:id/pompa/komut  { "komut": "durdur" | "baslat" }
 *   POST http://127.0.0.1:8085/api/wells/:id/scenario     { "scenario": "auto" | "normal" | "warning" | "critical" }
 *   WS   ws://127.0.0.1:8085/ws                           (Her saniye canlı JSON telemetri yayını)
 */

'use strict';

const http = require('http');
const crypto = require('crypto');

const PORT = Number(process.env.PORT) || 8085;
const HOST = process.env.HOST || '0.0.0.0';
const FASTAPI_TARGET = (process.env.FASTAPI_TARGET || 'http://192.168.1.7:8000').replace(/\/$/, '');
const LIVE_WINDOW_SECONDS = 60;

const round2 = (v) => Math.round(v * 100) / 100;
const round1 = (v) => Math.round(v * 10) / 10;

// ---------------------------------------------------------------------------
// Başlangıç Kuyu Verileri (Onur'un JSON sözleşmesiyle uyumlu alan adları)
// ---------------------------------------------------------------------------
function buildInitialState() {
  const nowMs = Math.floor(Date.now() / 1000) * 1000;

  // KUYU-01 geçmiş 18 saatlik seri
  const k1MinutesAgo = [
    1080, 1020, 960, 900, 840, 780,
    720, 685, 650, 615, 580, 545, 510, 475, 440, 405,
    360, 330, 305, 275, 245, 220, 190, 165, 140, 115,
    95, 75, 55, 40, 25, 12, 0,
  ];
  const k1WaterVals = [
    16.4, 16.3, 16.2, 16.1, 15.9, 15.8,
    15.6, 15.5, 15.3, 15.1, 14.8, 14.6, 14.3, 14.0, 13.8, 13.5,
    13.2, 12.9, 12.6, 12.3, 11.9, 11.6, 11.4, 11.7, 12.1, 11.8,
    11.5, 11.2, 10.9, 10.7, 10.6, 10.8, 11.1,
  ];
  const k1CurrentVals = [
    13.8, 13.9, 14.0, 14.2, 14.4, 14.5,
    14.8, 15.0, 15.3, 15.6, 15.9, 16.2, 16.5, 16.8, 17.1, 17.4,
    17.7, 18.0, 18.4, 18.8, 19.3, 19.8, 20.1, 19.4, 18.6, 19.0,
    19.5, 19.9, 20.4, 20.2, 19.8, 19.4, 19.1,
  ];

  const k1Live = [];
  for (let s = LIVE_WINDOW_SECONDS; s >= 0; s--) {
    const ts = new Date(nowMs - s * 1000).toISOString();
    const progress = (LIVE_WINDOW_SECONDS - s) / LIVE_WINDOW_SECONDS;
    const seviye = round2(14.4 - 3.2 * progress + 0.14 * Math.sin(progress * Math.PI * 6));
    const akim = round2(15.6 + 3.4 * progress + 0.18 * Math.cos(progress * Math.PI * 5));
    const debi = round1(Math.max(4.5, 16.5 - 4.2 * progress + 0.4 * Math.sin(progress * Math.PI * 4)));
    k1Live.push({ timestamp: ts, seviye, akim, debi });
  }

  // KUYU-02 geçmiş 18 saatlik seri (güvenli bölgede)
  const k2History = [];
  const totalSteps = (18 * 60) / 30;
  for (let i = totalSteps; i >= 0; i--) {
    const ts = new Date(nowMs - i * 30 * 60 * 1000).toISOString();
    const progress = (totalSteps - i) / totalSteps;
    const seviye = round1(
      19.3 + 0.9 * Math.sin(progress * Math.PI * 2.4) - 0.35 * Math.cos(progress * Math.PI * 5.0)
    );
    const akim = round1(
      13.6 + 0.8 * Math.cos(progress * Math.PI * 2.2) + 0.3 * Math.sin(progress * Math.PI * 6.0)
    );
    k2History.push({ timestamp: ts, seviye, akim });
  }

  const k2Live = [];
  for (let s = LIVE_WINDOW_SECONDS; s >= 0; s--) {
    const ts = new Date(nowMs - s * 1000).toISOString();
    const progress = (LIVE_WINDOW_SECONDS - s) / LIVE_WINDOW_SECONDS;
    const seviye = round2(18.9 + 0.35 * Math.sin(progress * Math.PI * 4));
    const akim = round2(13.8 + 0.28 * Math.cos(progress * Math.PI * 4));
    const debi = round1(18.4 + 0.5 * Math.sin(progress * Math.PI * 3));
    k2Live.push({ timestamp: ts, seviye, akim, debi });
  }

  return [
    {
      well_id: 'KUYU-01',
      device_id: 'esp32_kuyu_01',
      name: 'Kuzey Parsel Dalgıç Pompa',
      location: 'Karapınar / 14. Blok Tarım Alanı',
      water_warning_threshold: 13.5,
      water_critical_threshold: 12.0,
      current_warning_threshold: 17.0,
      current_critical_threshold: 18.5,
      pompa_durum: 'acik',
      scenario: 'auto',
      history: k1MinutesAgo.map((m, i) => ({
        timestamp: new Date(nowMs - m * 60 * 1000).toISOString(),
        seviye: k1WaterVals[i],
        akim: k1CurrentVals[i],
      })),
      live: k1Live,
    },
    {
      well_id: 'KUYU-02',
      device_id: 'esp32_kuyu_02',
      name: 'Güney Parsel Ana Kuyu',
      location: 'Çumra / 7. Blok Damla Sulama Hattı',
      water_warning_threshold: 15.5,
      water_critical_threshold: 14.0,
      current_warning_threshold: 16.0,
      current_critical_threshold: 17.5,
      pompa_durum: 'acik',
      scenario: 'auto',
      history: k2History,
      live: k2Live,
    },
  ];
}

const wells = buildInitialState();
let tickCount = 0;

function computeTargets(well) {
  const waterBand = well.water_warning_threshold - well.water_critical_threshold;
  const currentBand = well.current_critical_threshold - well.current_warning_threshold;

  // Pompa durdurulduysa akım ve debi 0'a iner, yeraltı su seviyesi toparlanır!
  if (well.pompa_durum === 'kapali') {
    return {
      targetSeviye: well.water_warning_threshold + waterBand * 1.4,
      targetAkim: 0.0,
      targetDebi: 0.0,
    };
  }

  if (well.scenario === 'normal') {
    return {
      targetSeviye: well.water_warning_threshold + waterBand * 1.15,
      targetAkim: well.current_warning_threshold - currentBand * 1.2,
      targetDebi: 17.8,
    };
  }
  if (well.scenario === 'warning') {
    return {
      targetSeviye: well.water_critical_threshold + waterBand * 0.45,
      targetAkim: well.current_warning_threshold + currentBand * 0.5,
      targetDebi: 13.4,
    };
  }
  if (well.scenario === 'critical') {
    return {
      targetSeviye: well.water_critical_threshold - waterBand * 0.85,
      targetAkim: well.current_critical_threshold + currentBand * 0.95,
      targetDebi: 8.6,
    };
  }

  // Otomatik mod: KUYU-01 Normal -> Uyarı -> Kritik -> Normal döngüsü yapar
  if (well.well_id === 'KUYU-01') {
    const wave = Math.sin((tickCount * 2 * Math.PI) / 28);
    const waterCenter = (well.water_warning_threshold + well.water_critical_threshold) / 2;
    const currentCenter = (well.current_warning_threshold + well.current_critical_threshold) / 2;
    return {
      targetSeviye: waterCenter - wave * (waterBand * 1.45),
      targetAkim: currentCenter + wave * (currentBand * 1.45),
      targetDebi: 13.5 - wave * 4.0,
    };
  }

  // KUYU-02 güvenli bölgede hafifçe salınır
  const gentle = Math.sin((tickCount * 2 * Math.PI) / 20);
  return {
    targetSeviye: well.water_warning_threshold + 3.4 + gentle * 0.45,
    targetAkim: well.current_warning_threshold - 2.2 - gentle * 0.35,
    targetDebi: 18.2 + gentle * 0.6,
  };
}

function advanceTick() {
  tickCount += 1;
  const now = new Date(Math.floor(Date.now() / 1000) * 1000);
  const nowIso = now.toISOString();
  const cutoffMs = now.getTime() - LIVE_WINDOW_SECONDS * 1000;

  const updates = wells.map((well) => {
    const prev = well.live[well.live.length - 1];
    const { targetSeviye, targetAkim, targetDebi } = computeTargets(well);

    let nextSeviye;
    let nextAkim;
    let nextDebi;

    if (well.pompa_durum === 'kapali') {
      // Pompa kapalıyken akım/debi sıfır, su seviyesi yavaşça toparlanır
      nextSeviye = round2(prev.seviye + (targetSeviye - prev.seviye) * 0.14);
      nextAkim = 0.0;
      nextDebi = 0.0;
    } else {
      const noiseW = (Math.random() - 0.5) * 0.12;
      const noiseC = (Math.random() - 0.5) * 0.16;
      const noiseF = (Math.random() - 0.5) * 0.25;
      nextSeviye = round2(Math.max(0.5, prev.seviye + (targetSeviye - prev.seviye) * 0.3 + noiseW));
      nextAkim = round2(Math.max(0.5, prev.akim + (targetAkim - prev.akim) * 0.3 + noiseC));
      nextDebi = round1(Math.max(0.0, prev.debi + (targetDebi - prev.debi) * 0.3 + noiseF));
    }

    const point = { timestamp: nowIso, seviye: nextSeviye, akim: nextAkim, debi: nextDebi };
    well.live = well.live.filter((p) => new Date(p.timestamp).getTime() >= cutoffMs);
    well.live.push(point);

    return {
      well_id: well.well_id,
      device_id: well.device_id,
      timestamp: nowIso,
      seviye: nextSeviye,
      akim: nextAkim,
      debi: nextDebi,
      pompa_durum: well.pompa_durum,
      scenario: well.scenario,
    };
  });

  broadcastWs({
    type: 'telemetry',
    timestamp: nowIso,
    wells: updates,
  });
}

// ---------------------------------------------------------------------------
// Minimal RFC 6455 WebSocket Uygulaması (Harici paket gerektirmez)
// ---------------------------------------------------------------------------
const wsClients = new Set();

function encodeWsTextFrame(text) {
  const payload = Buffer.from(text, 'utf8');
  const len = payload.length;
  let header;

  if (len < 126) {
    header = Buffer.alloc(2);
    header[0] = 0x81; // FIN + text opcode
    header[1] = len;
  } else if (len < 65536) {
    header = Buffer.alloc(4);
    header[0] = 0x81;
    header[1] = 126;
    header.writeUInt16BE(len, 2);
  } else {
    header = Buffer.alloc(10);
    header[0] = 0x81;
    header[1] = 127;
    header.writeBigUInt64BE(BigInt(len), 2);
  }

  return Buffer.concat([header, payload]);
}

function broadcastWs(obj) {
  if (wsClients.size === 0) return;
  const frame = encodeWsTextFrame(JSON.stringify(obj));
  for (const socket of wsClients) {
    if (!socket.destroyed && socket.writable) {
      socket.write(frame);
    } else {
      wsClients.delete(socket);
    }
  }
}

function handleWsUpgrade(req, socket) {
  const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
  if (url.pathname !== '/ws') {
    socket.write('HTTP/1.1 404 Not Found\r\n\r\n');
    socket.destroy();
    return;
  }

  const key = req.headers['sec-websocket-key'];
  if (!key) {
    socket.write('HTTP/1.1 400 Bad Request\r\n\r\n');
    socket.destroy();
    return;
  }

  const accept = crypto
    .createHash('sha1')
    .update(key + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11')
    .digest('base64');

  socket.write(
    'HTTP/1.1 101 Switching Protocols\r\n' +
      'Upgrade: websocket\r\n' +
      'Connection: Upgrade\r\n' +
      `Sec-WebSocket-Accept: ${accept}\r\n\r\n`
  );

  wsClients.add(socket);
  console.log(`[WS] İstemci bağlandı (aktif: ${wsClients.size})`);

  // Bağlanır bağlanmaz mevcut snapshot'ı gönder
  const snapshot = {
    type: 'telemetry',
    timestamp: new Date().toISOString(),
    wells: wells.map((w) => {
      const latest = w.live[w.live.length - 1];
      return {
        well_id: w.well_id,
        device_id: w.device_id,
        timestamp: latest.timestamp,
        seviye: latest.seviye,
        akim: latest.akim,
        debi: latest.debi,
        pompa_durum: w.pompa_durum,
        scenario: w.scenario,
      };
    }),
  };
  socket.write(encodeWsTextFrame(JSON.stringify(snapshot)));

  socket.on('data', (buf) => {
    if (buf.length < 2) return;
    const opcode = buf[0] & 0x0f;
    // Close frame
    if (opcode === 0x8) {
      wsClients.delete(socket);
      socket.end();
    } else if (opcode === 0x9) {
      // Ping -> Pong
      const pong = Buffer.from([0x8a, 0x00]);
      socket.write(pong);
    }
  });

  const cleanup = () => {
    if (wsClients.delete(socket)) {
      console.log(`[WS] İstemci ayrıldı (aktif: ${wsClients.size})`);
    }
  };
  socket.on('close', cleanup);
  socket.on('error', cleanup);
}

// ---------------------------------------------------------------------------
// HTTP REST API
// ---------------------------------------------------------------------------
function sendJson(res, statusCode, data) {
  const body = JSON.stringify(data);
  res.writeHead(statusCode, {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': 'Content-Type',
  });
  res.end(body);
}

function readJsonBody(req) {
  return new Promise((resolve, reject) => {
    let raw = '';
    req.on('data', (chunk) => {
      raw += chunk;
      if (raw.length > 1024 * 64) {
        reject(new Error('Body too large'));
      }
    });
    req.on('end', () => {
      if (!raw.trim()) return resolve({});
      try {
        resolve(JSON.parse(raw));
      } catch (e) {
        reject(e);
      }
    });
    req.on('error', reject);
  });
}

const server = http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') {
    res.writeHead(204, {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Content-Type',
    });
    return res.end();
  }

  const url = new URL(req.url || '/', `http://${req.headers.host || 'localhost'}`);
  const path = url.pathname;

  // Chrome Web'den Onur'un CORS başlığı olmayan FastAPI sunucusuna (192.168.1.7:8000)
  // erişebilmek için şeffaf CORS proxy'si: /proxy/fastapi/... -> http://192.168.1.7:8000/...
  if (path.startsWith('/proxy/fastapi')) {
    const subPath = path.slice('/proxy/fastapi'.length) || '/';
    const targetUrl = `${FASTAPI_TARGET}${subPath}${url.search}`;
    try {
      const upstream = await fetch(targetUrl, {
        method: req.method,
        headers: { Accept: 'application/json' },
      });
      const text = await upstream.text();
      res.writeHead(upstream.status, {
        'Content-Type': upstream.headers.get('content-type') || 'application/json; charset=utf-8',
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
      });
      return res.end(text);
    } catch (err) {
      return sendJson(res, 502, {
        error: `FastAPI proxy hatası (${targetUrl}): ${err.message}`,
      });
    }
  }

  if (req.method === 'GET' && path === '/api/health') {
    return sendJson(res, 200, {
      status: 'ok',
      ws_clients: wsClients.size,
      timestamp: new Date().toISOString(),
    });
  }

  if (req.method === 'GET' && path === '/api/wells') {
    return sendJson(res, 200, {
      timestamp: new Date().toISOString(),
      wells,
    });
  }

  // POST /api/wells/:id/pompa/komut  { "komut": "durdur" | "baslat" }
  const pumpMatch = path.match(/^\/api\/wells\/([^/]+)\/pompa\/komut$/);
  if (req.method === 'POST' && pumpMatch) {
    const wellId = decodeURIComponent(pumpMatch[1]);
    const well = wells.find((w) => w.well_id === wellId);
    if (!well) {
      return sendJson(res, 404, { error: `Kuyu bulunamadı: ${wellId}` });
    }

    try {
      const body = await readJsonBody(req);
      const komut = String(body.komut || '').toLowerCase();
      if (komut !== 'durdur' && komut !== 'baslat') {
        return sendJson(res, 400, {
          error: 'Geçersiz komut. "durdur" veya "baslat" bekleniyor.',
        });
      }

      well.pompa_durum = komut === 'durdur' ? 'kapali' : 'acik';
      const nowIso = new Date(Math.floor(Date.now() / 1000) * 1000).toISOString();
      const prev = well.live[well.live.length - 1];

      // Komut verildiğinde anında akım/debi tepkisini yayınla
      const immediatePoint = {
        timestamp: nowIso,
        seviye: prev.seviye,
        akim: well.pompa_durum === 'kapali' ? 0.0 : Math.max(13.5, prev.akim),
        debi: well.pompa_durum === 'kapali' ? 0.0 : 15.0,
      };
      well.live.push(immediatePoint);

      console.log(
        `[POMPA] ${well.well_id} -> komut="${komut}", yeni durum="${well.pompa_durum}"`
      );

      broadcastWs({
        type: 'pump_status',
        timestamp: nowIso,
        well_id: well.well_id,
        device_id: well.device_id,
        pompa_durum: well.pompa_durum,
        seviye: immediatePoint.seviye,
        akim: immediatePoint.akim,
        debi: immediatePoint.debi,
      });

      return sendJson(res, 200, {
        ok: true,
        well_id: well.well_id,
        pompa_durum: well.pompa_durum,
        timestamp: nowIso,
      });
    } catch (err) {
      return sendJson(res, 400, { error: `Geçersiz JSON: ${err.message}` });
    }
  }

  // POST /api/wells/:id/scenario  { "scenario": "auto" | "normal" | "warning" | "critical" }
  const scenarioMatch = path.match(/^\/api\/wells\/([^/]+)\/scenario$/);
  if (req.method === 'POST' && scenarioMatch) {
    const wellId = decodeURIComponent(scenarioMatch[1]);
    const well = wells.find((w) => w.well_id === wellId);
    if (!well) {
      return sendJson(res, 404, { error: `Kuyu bulunamadı: ${wellId}` });
    }

    try {
      const body = await readJsonBody(req);
      const scenario = String(body.scenario || '').toLowerCase();
      if (!['auto', 'normal', 'warning', 'critical'].includes(scenario)) {
        return sendJson(res, 400, { error: 'Geçersiz senaryo.' });
      }

      well.scenario = scenario;
      console.log(`[SENARYO] ${well.well_id} -> ${scenario}`);
      return sendJson(res, 200, {
        ok: true,
        well_id: well.well_id,
        scenario: well.scenario,
      });
    } catch (err) {
      return sendJson(res, 400, { error: `Geçersiz JSON: ${err.message}` });
    }
  }

  return sendJson(res, 404, { error: 'Uç nokta bulunamadı' });
});

server.on('upgrade', handleWsUpgrade);

server.listen(PORT, HOST, () => {
  console.log('===============================================================');
  console.log(' TEKNOFEST Akıllı Yeraltı Suyu - Sahte API & WebSocket Sunucusu');
  console.log('===============================================================');
  console.log(` REST API : http://127.0.0.1:${PORT}/api/wells`);
  console.log(` WebSocket: ws://127.0.0.1:${PORT}/ws`);
  console.log(` FastAPI  : http://127.0.0.1:${PORT}/proxy/fastapi -> ${FASTAPI_TARGET}`);
  console.log(' Durdurmak için Ctrl+C tuşlarına basın.');
  console.log('===============================================================');
});

setInterval(advanceTick, 1000);
