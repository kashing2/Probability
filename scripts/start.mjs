/**
 * Starts the production build outside Docker: npm run build && npm start.
 * The build leaves its static files to be copied, and its server changes the working folder, so a relative STORAGE_DIR
 * would point somewhere the worker does not look.
 */
import { cpSync, existsSync } from 'node:fs';
import path from 'node:path';

const app = path.resolve('.next/standalone');
if (!existsSync(app)) throw new Error('There is no build yet. Run "npm run build" first.');
if (existsSync('.env')) process.loadEnvFile('.env');
cpSync('.next/static', path.join(app, '.next/static'), { recursive: true });
cpSync('public', path.join(app, 'public'), { recursive: true });
process.env.NODE_ENV = 'production';
process.env.STORAGE_DIR = path.resolve(process.env.STORAGE_DIR || './var/storage');
await import(path.join(app, 'server.js'));
