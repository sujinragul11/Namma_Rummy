// Under Node (the scripts in src/database, the tests) the settings come from backend/.env.
// On Cloudflare they are the Worker's variables and secrets, already in process.env.
if (typeof WebSocketPair === 'undefined') require('dotenv').config();

// Settings the server needs before it faces the public. In development every one of them
// has a working default; with NODE_ENV=production the server refuses every request until
// they are set (see `problems`), so a placeholder can never go live by accident.
// On Cloudflare they are set in wrangler.jsonc and with `wrangler secret put`.

const DEV_JWT_SECRET = 'your-secret-key';
const MIN_SECRET_LENGTH = 32;

const isProduction = process.env.NODE_ENV === 'production';

const config = {
  isProduction,
  jwtSecret: process.env.JWT_SECRET || DEV_JWT_SECRET,
  // Shown on the privacy policy, the terms and the account deletion page
  appName: process.env.APP_NAME || 'Namma Rummy',
  legalOwner: process.env.LEGAL_OWNER || '',
  supportEmail: process.env.SUPPORT_EMAIL || '',
  // What is missing for production; empty when nothing is
  problems: [],
};

const { problems } = config;
if (config.jwtSecret === DEV_JWT_SECRET || config.jwtSecret.length < MIN_SECRET_LENGTH) {
  problems.push(`JWT_SECRET must be a random text of at least ${MIN_SECRET_LENGTH} characters`);
}
if (!config.legalOwner) {
  problems.push('LEGAL_OWNER must name the person or company that publishes the app');
}
if (!config.supportEmail) {
  problems.push('SUPPORT_EMAIL must be an address players can write to');
}
// The tests' fixed sign-up code would let anyone register any phone number
if (isProduction && process.env.SMS_TEST_CODE) {
  problems.push('SMS_TEST_CODE is for the tests only: remove it (set the TWILIO_* values to send real codes)');
}

if (!isProduction) problems.length = 0; // development runs on the defaults

module.exports = config;
