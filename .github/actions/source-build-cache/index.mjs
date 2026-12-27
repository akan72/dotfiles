import * as toolkit from '@actions/cache';
import { appendFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { runCache } from './cache.mjs';

const hit = await runCache(toolkit, homedir(), process.env.INPUT_OPERATION, process.env.INPUT_KEY);
if (hit !== undefined) appendFileSync(process.env.GITHUB_OUTPUT, `hit=${hit}\n`);
