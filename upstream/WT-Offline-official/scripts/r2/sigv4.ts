/**
 * Minimal AWS Signature Version 4 S3 client for Cloudflare R2 (zero external dependencies).
 * Supports HEAD, GET, PUT, and resumable multipart uploads against R2's path-style S3 endpoint.
 */
import { createHash, createHmac } from 'node:crypto';
import { existsSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { request as httpsRequest } from 'node:https';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

export interface R2ClientConfig {
  /** Account S3 API endpoint, e.g. `https://<account-id>.r2.cloudflarestorage.com`. */
  readonly endpoint: string;
  readonly bucket: string;
  readonly accessKeyId: string;
  readonly secretAccessKey: string;
  readonly region?: string;
}

export interface R2HeadResult {
  readonly exists: boolean;
  readonly contentLength: number | null;
  readonly sha256Meta: string | null;
}

export interface R2PutOptions {
  readonly key: string;
  readonly body: Uint8Array;
  readonly contentType: string;
  readonly cacheControl: string;
  readonly sha256Hex?: string;
}

interface HttpResult {
  readonly status: number;
  readonly headers: Readonly<Record<string, string>>;
  readonly text: string;
}

interface MultipartCheckpoint {
  readonly bucket: string;
  readonly key: string;
  readonly sha256Hex: string;
  readonly partBytes: number;
  readonly uploadId: string;
  readonly parts: Record<string, string>;
}

const EMPTY_SHA256 = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
const MULTIPART_THRESHOLD_BYTES = 32 * 1024 * 1024;
const MULTIPART_PART_BYTES = 8 * 1024 * 1024;
const PART_MAX_ATTEMPTS = 8;
const REQUEST_TIMEOUT_MS = 180_000;

export class R2Client {
  readonly #endpoint: URL;
  readonly #bucket: string;
  readonly #accessKeyId: string;
  readonly #secretAccessKey: string;
  readonly #region: string;

  constructor(config: R2ClientConfig) {
    const endpoint = new URL(config.endpoint);
    if (endpoint.protocol !== 'https:') throw new Error('R2_ENDPOINT must be an https:// URL.');
    this.#endpoint = endpoint;
    this.#bucket = config.bucket;
    this.#accessKeyId = config.accessKeyId;
    this.#secretAccessKey = config.secretAccessKey;
    this.#region = config.region ?? 'auto';
  }

  async headObject(key: string): Promise<R2HeadResult> {
    const response = await this.#send('HEAD', key, undefined, {});
    if (response.status === 404) return { exists: false, contentLength: null, sha256Meta: null };
    if (response.status < 200 || response.status >= 300) {
      throw new Error(`R2 HEAD ${key} failed with HTTP ${response.status}.`);
    }
    const lengthHeader = response.headers['content-length'] ?? null;
    const contentLength = lengthHeader !== null && /^\d+$/.test(lengthHeader) ? Number(lengthHeader) : null;
    return {
      exists: true,
      contentLength,
      sha256Meta: response.headers['x-amz-meta-sha256'] ?? null,
    };
  }

  async getObjectText(key: string): Promise<string | null> {
    const response = await this.#send('GET', key, undefined, {});
    if (response.status === 404) return null;
    if (response.status < 200 || response.status >= 300) {
      throw new Error(`R2 GET ${key} failed with HTTP ${response.status}: ${response.text}`);
    }
    return response.text;
  }

  async putObject(options: R2PutOptions): Promise<void> {
    const sha256Hex = options.sha256Hex ?? sha256(options.body);
    if (options.body.byteLength > MULTIPART_THRESHOLD_BYTES) {
      await this.#putObjectMultipart(options, sha256Hex);
      return;
    }
    const extraHeaders: Record<string, string> = {
      'content-type': options.contentType,
      'cache-control': options.cacheControl,
      'x-amz-meta-sha256': sha256Hex,
    };
    const response = await this.#send('PUT', options.key, options.body, extraHeaders, sha256Hex);
    if (response.status < 200 || response.status >= 300) {
      throw new Error(`R2 PUT ${options.key} failed with HTTP ${response.status}: ${response.text}`);
    }
  }

  async #putObjectMultipart(options: R2PutOptions, sha256Hex: string): Promise<void> {
    const checkpointFile = this.#checkpointPath(options.key, sha256Hex);
    let checkpoint = this.#loadCheckpoint(checkpointFile, options.key, sha256Hex);

    if (checkpoint) {
      const doneCount = Object.keys(checkpoint.parts).length;
      console.info(`  resuming multipart upload (${doneCount} parts already uploaded)`);
    } else {
      const uploadId = await this.#createMultipartUpload(options, sha256Hex);
      checkpoint = {
        bucket: this.#bucket,
        key: options.key,
        sha256Hex,
        partBytes: MULTIPART_PART_BYTES,
        uploadId,
        parts: {},
      };
      this.#saveCheckpoint(checkpointFile, checkpoint);
    }

    const total = options.body.byteLength;
    const totalParts = Math.ceil(total / checkpoint.partBytes);

    // Reconcile against R2's actual stored parts so missing/dropped parts are re-uploaded
    // without losing already-uploaded parts.
    const serverParts = await this.#listParts(options.key, checkpoint.uploadId);
    if (serverParts === null) {
      rmSync(checkpointFile, { force: true });
      const uploadId = await this.#createMultipartUpload(options, sha256Hex);
      checkpoint = {
        bucket: this.#bucket,
        key: options.key,
        sha256Hex,
        partBytes: MULTIPART_PART_BYTES,
        uploadId,
        parts: {},
      };
      this.#saveCheckpoint(checkpointFile, checkpoint);
    } else {
      let dropped = 0;
      for (const nStr of Object.keys(checkpoint.parts)) {
        const remoteEtag = serverParts.get(Number(nStr));
        if (!remoteEtag) {
          delete checkpoint.parts[nStr];
          dropped++;
        } else {
          checkpoint.parts[nStr] = remoteEtag;
        }
      }
      for (const [n, remoteEtag] of serverParts.entries()) {
        if (!checkpoint.parts[String(n)]) checkpoint.parts[String(n)] = remoteEtag;
      }
      if (dropped > 0) {
        console.warn(`  R2 is missing ${dropped} part(s) from checkpoint; will re-upload only missing part(s).`);
        this.#saveCheckpoint(checkpointFile, checkpoint);
      } else {
        console.info(`  verified on R2: ${serverParts.size}/${totalParts} part(s) present`);
      }
    }

    for (let partNumber = 1; partNumber <= totalParts; partNumber++) {
      if (checkpoint.parts[String(partNumber)]) continue;
      const start = (partNumber - 1) * checkpoint.partBytes;
      const end = Math.min(start + checkpoint.partBytes, total);
      const chunk = options.body.subarray(start, end);
      const partHash = sha256(chunk);
      let etag: string;
      try {
        etag = await this.#uploadPartWithRetry(options.key, checkpoint.uploadId, partNumber, chunk, partHash);
      } catch (error) {
        if (error instanceof Error && error.message.includes('NoSuchUpload')) {
          rmSync(checkpointFile, { force: true });
        }
        throw error;
      }
      checkpoint.parts[String(partNumber)] = cleanEtag(etag);
      this.#saveCheckpoint(checkpointFile, checkpoint);
      console.info(`  part ${partNumber}/${totalParts} (${(end / 1048576).toFixed(1)}/${(total / 1048576).toFixed(1)} MB)`);
    }

    const completeResp = await this.#completeMultipart(options.key, checkpoint.uploadId, totalParts, checkpoint.parts);
    if (completeResp.status < 200 || completeResp.status >= 300 || completeResp.text.includes('<Error>')) {
      if (completeResp.text.includes('NoSuchUpload')) rmSync(checkpointFile, { force: true });
      throw new Error(`R2 CompleteMultipartUpload ${options.key} failed with HTTP ${completeResp.status}: ${completeResp.text}`);
    }
    rmSync(checkpointFile, { force: true });
  }

  async #listParts(key: string, uploadId: string): Promise<Map<number, string> | null> {
    const found = new Map<number, string>();
    let marker: string | undefined;
    for (;;) {
      const query: Record<string, string> = marker
        ? { 'part-number-marker': marker, uploadId }
        : { uploadId };
      const resp = await this.#send('GET', key, undefined, {}, EMPTY_SHA256, query);
      if (resp.status === 404 || resp.text.includes('NoSuchUpload')) return null;
      if (resp.status < 200 || resp.status >= 300) {
        throw new Error(`R2 ListParts ${key} failed with HTTP ${resp.status}: ${resp.text}`);
      }
      for (const m of resp.text.matchAll(/<Part>([\s\S]*?)<\/Part>/g)) {
        const block = m[1]!;
        const num = block.match(/<PartNumber>(\d+)<\/PartNumber>/)?.[1];
        const etag = block.match(/<ETag>([^<]+)<\/ETag>/)?.[1];
        if (num && etag) found.set(Number(num), cleanEtag(etag));
      }
      const truncated = /<IsTruncated>\s*true\s*<\/IsTruncated>/i.test(resp.text);
      if (!truncated) break;
      const next = resp.text.match(/<NextPartNumberMarker>(\d+)<\/NextPartNumberMarker>/)?.[1];
      if (!next || next === marker) break;
      marker = next;
    }
    return found;
  }

  async #completeMultipart(
    key: string,
    uploadId: string,
    totalParts: number,
    parts: Readonly<Record<string, string>>,
  ): Promise<HttpResult> {
    const buildXml = (quote: boolean): Buffer => {
      const items = Array.from({ length: totalParts }, (_, i) => {
        const n = i + 1;
        const hex = cleanEtag(parts[String(n)] ?? '');
        const tag = quote ? `&quot;${hex}&quot;` : hex;
        return `<Part><PartNumber>${n}</PartNumber><ETag>${tag}</ETag></Part>`;
      }).join('');
      return Buffer.from(
        `<CompleteMultipartUpload xmlns="http://s3.amazonaws.com/doc/2006-03-01/">${items}</CompleteMultipartUpload>`,
        'utf8',
      );
    };
    const xml1 = buildXml(false);
    const resp1 = await this.#send('POST', key, xml1, { 'content-type': 'application/xml' }, sha256(xml1), { uploadId });
    if (resp1.status >= 200 && resp1.status < 300 && !resp1.text.includes('<Error>')) return resp1;
    if (resp1.text.includes('InvalidPart')) {
      const xml2 = buildXml(true);
      return this.#send('POST', key, xml2, { 'content-type': 'application/xml' }, sha256(xml2), { uploadId });
    }
    return resp1;
  }

  async #createMultipartUpload(options: R2PutOptions, sha256Hex: string): Promise<string> {
    const initHeaders: Record<string, string> = {
      'content-type': options.contentType,
      'cache-control': options.cacheControl,
      'x-amz-meta-sha256': sha256Hex,
    };
    const initResp = await this.#send('POST', options.key, undefined, initHeaders, EMPTY_SHA256, { uploads: '' });
    if (initResp.status < 200 || initResp.status >= 300) {
      throw new Error(`R2 CreateMultipartUpload ${options.key} failed with HTTP ${initResp.status}: ${initResp.text}`);
    }
    const uploadId = initResp.text.match(/<UploadId>([^<]+)<\/UploadId>/)?.[1];
    if (!uploadId) {
      throw new Error(`R2 CreateMultipartUpload ${options.key} response missing <UploadId>.`);
    }
    return uploadId;
  }

  async #uploadPartWithRetry(
    key: string,
    uploadId: string,
    partNumber: number,
    chunk: Uint8Array,
    partHash: string,
  ): Promise<string> {
    let lastError: unknown;
    for (let attempt = 1; attempt <= PART_MAX_ATTEMPTS; attempt++) {
      try {
        const resp = await this.#send('PUT', key, chunk, {}, partHash, {
          partNumber: String(partNumber),
          uploadId,
        });
        if (resp.status >= 200 && resp.status < 300) {
          const etag = resp.headers['etag'];
          if (!etag) throw new Error(`R2 UploadPart ${partNumber} succeeded without ETag header.`);
          return etag;
        }
        if (resp.status < 500 && resp.status !== 408 && resp.status !== 429) {
          throw new Error(`R2 UploadPart ${key}#${partNumber} failed with HTTP ${resp.status}: ${resp.text}`);
        }
        lastError = new Error(`HTTP ${resp.status}: ${resp.text.slice(0, 160)}`);
      } catch (error) {
        if (error instanceof Error && error.message.startsWith('R2 UploadPart ')) throw error;
        lastError = error;
      }
      if (attempt < PART_MAX_ATTEMPTS) {
        const delayMs = Math.min(25_000, 2000 * attempt);
        const reason = lastError instanceof Error ? lastError.message : String(lastError);
        console.warn(`  part ${partNumber} attempt ${attempt}/${PART_MAX_ATTEMPTS} failed (${reason}), retrying in ${delayMs / 1000}s...`);
        await new Promise((r) => setTimeout(r, delayMs));
      }
    }
    throw lastError instanceof Error ? lastError : new Error(String(lastError));
  }

  #checkpointPath(key: string, sha256Hex: string): string {
    const id = sha256(`${this.#bucket}:${key}:${sha256Hex}`).slice(0, 16);
    return join(tmpdir(), `wto-r2-multipart-${id}.json`);
  }

  #loadCheckpoint(path: string, key: string, sha256Hex: string): MultipartCheckpoint | null {
    if (!existsSync(path)) return null;
    try {
      const data = JSON.parse(readFileSync(path, 'utf8')) as Partial<MultipartCheckpoint>;
      if (
        data.bucket === this.#bucket &&
        data.key === key &&
        data.sha256Hex === sha256Hex &&
        typeof data.partBytes === 'number' &&
        data.partBytes >= 5 * 1024 * 1024 &&
        typeof data.uploadId === 'string' &&
        data.uploadId.length > 0 &&
        data.parts &&
        typeof data.parts === 'object'
      ) {
        return data as MultipartCheckpoint;
      }
    } catch {
      // Ignore corrupt checkpoint and start fresh.
    }
    return null;
  }

  #saveCheckpoint(path: string, checkpoint: MultipartCheckpoint): void {
    writeFileSync(path, JSON.stringify(checkpoint), 'utf8');
  }

  async #send(
    method: 'HEAD' | 'GET' | 'PUT' | 'POST' | 'DELETE',
    key: string,
    body: Uint8Array | undefined,
    extraHeaders: Record<string, string>,
    payloadHash = EMPTY_SHA256,
    queryParams?: Readonly<Record<string, string>>,
  ): Promise<HttpResult> {
    const normalizedKey = key.replace(/^\/+/, '');
    const canonicalUri = `/${encodeSegment(this.#bucket)}/${normalizedKey.split('/').map(encodeSegment).join('/')}`;
    const canonicalQuery = queryParams
      ? Object.entries(queryParams)
        .map(([k, v]): [string, string] => [encodeSegment(k), encodeSegment(v)])
        .sort((a, b) => a[0].localeCompare(b[0]) || a[1].localeCompare(b[1]))
        .map(([k, v]) => `${k}=${v}`)
        .join('&')
      : '';
    const url = new URL(canonicalQuery ? `${canonicalUri}?${canonicalQuery}` : canonicalUri, this.#endpoint);

    const now = new Date();
    const amzDate = formatAmzDate(now);
    const dateStamp = amzDate.slice(0, 8);

    const signedEntries: [string, string][] = [
      ['host', url.host],
      ['x-amz-content-sha256', payloadHash],
      ['x-amz-date', amzDate],
    ];
    for (const [name, value] of Object.entries(extraHeaders)) {
      const lower = name.toLowerCase();
      if (lower.startsWith('x-amz-')) signedEntries.push([lower, value.trim()]);
    }
    signedEntries.sort((a, b) => a[0].localeCompare(b[0]));

    const canonicalHeaders = signedEntries.map(([k, v]) => `${k}:${v}\n`).join('');
    const signedHeaders = signedEntries.map(([k]) => k).join(';');
    const canonicalRequest = [method, canonicalUri, canonicalQuery, canonicalHeaders, signedHeaders, payloadHash].join('\n');
    const credentialScope = `${dateStamp}/${this.#region}/s3/aws4_request`;
    const stringToSign = ['AWS4-HMAC-SHA256', amzDate, credentialScope, sha256(canonicalRequest)].join('\n');

    const signingKey = deriveSigningKey(this.#secretAccessKey, dateStamp, this.#region, 's3');
    const signature = hmacHex(signingKey, stringToSign);
    const authorization = `AWS4-HMAC-SHA256 Credential=${this.#accessKeyId}/${credentialScope}, SignedHeaders=${signedHeaders}, Signature=${signature}`;

    const bodyBuffer = body ? Buffer.from(body.buffer, body.byteOffset, body.byteLength) : undefined;
    const headers: Record<string, string> = {
      ...extraHeaders,
      'x-amz-date': amzDate,
      'x-amz-content-sha256': payloadHash,
      authorization,
      connection: 'close',
      ...(bodyBuffer ? { 'content-length': String(bodyBuffer.byteLength) } : {}),
    };

    return new Promise<HttpResult>((resolve, reject) => {
      const req = httpsRequest(
        {
          protocol: url.protocol,
          hostname: url.hostname,
          port: url.port || 443,
          path: `${url.pathname}${url.search}`,
          method,
          headers,
          agent: false,
          timeout: REQUEST_TIMEOUT_MS,
        },
        (res) => {
          const chunks: Buffer[] = [];
          res.on('data', (chunk: Buffer) => chunks.push(chunk));
          res.on('end', () => {
            const normalized: Record<string, string> = {};
            for (const [k, v] of Object.entries(res.headers)) {
              if (typeof v === 'string') normalized[k.toLowerCase()] = v;
              else if (Array.isArray(v)) normalized[k.toLowerCase()] = v.join(', ');
            }
            resolve({
              status: res.statusCode ?? 0,
              headers: normalized,
              text: Buffer.concat(chunks).toString('utf8'),
            });
          });
          res.on('error', reject);
        },
      );
      req.on('timeout', () => {
        req.destroy(new Error(`HTTPS request timed out after ${REQUEST_TIMEOUT_MS / 1000}s`));
      });
      req.on('error', reject);
      if (bodyBuffer) req.end(bodyBuffer);
      else req.end();
    });
  }
}

export function sha256(data: string | Uint8Array): string {
  return createHash('sha256').update(data).digest('hex');
}

function hmac(key: string | Buffer, data: string): Buffer {
  return createHmac('sha256', key).update(data, 'utf8').digest();
}

function hmacHex(key: Buffer, data: string): string {
  return createHmac('sha256', key).update(data, 'utf8').digest('hex');
}

function deriveSigningKey(secretKey: string, dateStamp: string, region: string, service: string): Buffer {
  const kDate = hmac(`AWS4${secretKey}`, dateStamp);
  const kRegion = hmac(kDate, region);
  const kService = hmac(kRegion, service);
  return hmac(kService, 'aws4_request');
}

function formatAmzDate(date: Date): string {
  return date.toISOString().replace(/[:-]|\.\d{3}/g, '');
}

function cleanEtag(etag: string): string {
  return etag.replace(/&quot;|"/g, '').trim();
}

function encodeSegment(segment: string): string {
  return encodeURIComponent(segment).replace(/[!'()*]/g, (char) => `%${char.charCodeAt(0).toString(16).toUpperCase()}`);
}
