import { createHash } from 'node:crypto';
import { createWriteStream } from 'node:fs';
import { mkdir, rename, unlink } from 'node:fs/promises';
import { dirname } from 'node:path';
import { Transform, type Readable } from 'node:stream';
import { pipeline } from 'node:stream/promises';
import { net, type IncomingMessage } from 'electron';
import { PatchPackError } from '@wto/patcher';
import type { ReleaseSource } from './release-feed.ts';

const GITHUB_ASSET_HOSTS = new Set(['github.com', 'release-assets.githubusercontent.com', 'objects.githubusercontent.com']);
export const UPDATE_USER_AGENT = 'WTOffline-Launcher';
export const RELEASE_MANIFEST_MAX_BYTES = 2 * 1024 * 1024;
export const RELEASE_SIGNATURE_MAX_BYTES = 1024;

export class FeedUnreachableError extends Error {
  override readonly name = 'FeedUnreachableError';
}

function isReleaseAsset(value: string, source: ReleaseSource): boolean {
  try {
    const url = new URL(value);
    if (url.protocol !== 'https:' || url.username || url.password) return false;
    return !source.githubDownloads || (!url.port && GITHUB_ASSET_HOSTS.has(url.hostname));
  } catch {
    return false;
  }
}

/** Download over HTTPS, including redirects, without sending session credentials. */
export function requestReleaseAsset(
  url: URL, signal: AbortSignal, source: ReleaseSource,
): Promise<IncomingMessage & Readable> {
  if (signal.aborted) return Promise.reject(new FeedUnreachableError('The release download timed out.'));
  if (!isReleaseAsset(url.href, source)) {
    return Promise.reject(new FeedUnreachableError('The release asset URL is not allowed.'));
  }
  return new Promise((resolve, reject) => {
    const request = net.request({ url: url.href, credentials: 'omit', redirect: 'manual' });
    request.setHeader('User-Agent', UPDATE_USER_AGENT);
    const cleanup = (): void => signal.removeEventListener('abort', abort);
    const fail = (error: FeedUnreachableError): void => {
      cleanup();
      reject(error);
      request.abort();
    };
    const abort = (): void => fail(new FeedUnreachableError('The release download timed out.'));
    signal.addEventListener('abort', abort, { once: true });

    request.once('error', (error) => {
      cleanup();
      reject(new FeedUnreachableError('The release asset could not be downloaded.', { cause: error }));
    });
    request.on('redirect', (_status, _method, destination) => {
      if (isReleaseAsset(destination, source)) request.followRedirect();
      else fail(new FeedUnreachableError('The release asset redirected to a disallowed URL.'));
    });
    request.once('response', (response) => {
      if (response.statusCode !== 200) {
        fail(new FeedUnreachableError(`The update source answered HTTP ${response.statusCode} for a release asset.`));
        return;
      }
      const stream = response as IncomingMessage & Readable;
      stream.once('end', cleanup);
      stream.once('close', cleanup);
      resolve(stream);
    });
    request.end();
  });
}

export async function* releaseAssetChunks(response: Readable): AsyncGenerator<Buffer> {
  try {
    for await (const chunk of response) yield chunk as Buffer;
  } catch (error) {
    throw new FeedUnreachableError('The release asset download was interrupted.', { cause: error });
  }
}

export async function readReleaseAsset(
  url: URL, limit: number, signal: AbortSignal, source: ReleaseSource,
): Promise<Uint8Array> {
  const response = await requestReleaseAsset(url, signal, source);
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of releaseAssetChunks(response)) {
    size += chunk.length;
    if (size > limit) throw new PatchPackError('size', 'the release asset is larger than expected');
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

/** Stream a large, signed asset to disk and install the file only after its size and hash match. */
export async function stageReleaseAsset(
  url: URL, source: ReleaseSource, file: { readonly size: number; readonly sha256: string }, target: string,
  report: (progress: { received: number; total: number }) => void,
): Promise<void> {
  const partial = target + '.partial';
  const deadline = AbortSignal.timeout(30 * 60_000);
  const hash = createHash('sha256');
  let received = 0;
  let reportedAt = 0;
  try {
    await mkdir(dirname(target), { recursive: true });
    await removePartial(partial);
    const response = await requestReleaseAsset(url, deadline, source);
    const monitor = new Transform({
      transform(chunk: Buffer, _encoding, done) {
        received += chunk.length;
        if (received > file.size) {
          done(new PatchPackError('size', 'The download is larger than its signed size.'));
          return;
        }
        hash.update(chunk);
        if (received === file.size || Date.now() - reportedAt >= 200) {
          reportedAt = Date.now();
          report({ received, total: file.size });
        }
        done(null, chunk);
      },
    });
    await pipeline(releaseAssetChunks(response), monitor, createWriteStream(partial, { flags: 'wx' }), { signal: deadline });
    if (received !== file.size) throw new FeedUnreachableError('The update download is incomplete.');
    if (hash.digest('hex') !== file.sha256) throw new PatchPackError('signature', 'The download does not match the signed release.');
    await rename(partial, target);
  } catch (error) {
    if (deadline.aborted) throw new FeedUnreachableError('The update download timed out.', { cause: error });
    throw error;
  } finally {
    await removePartial(partial).catch((error: unknown) => console.warn('[release-assets] removing a partial download failed:', error));
  }
}

async function removePartial(path: string): Promise<void> {
  await unlink(path).catch((error: NodeJS.ErrnoException) => {
    if (error.code !== 'ENOENT') throw error;
  });
}
