// Announces a new version of the app, so that the older ones offer the update when they start
// (models/AppRelease.js). Run it once the store shows the new version: before that the button
// would lead to a store page without the update. Where the server's database settings are
// (.env, or the host's environment; set-app-version.bat in the repo root does the live one):
//
//   npm run app-version                                  what is announced now
//   npm run app-version -- android 1.0.8                 1.0.8 is out; older ones may still play
//   npm run app-version -- android 1.0.8 --minimum 1.0.8 older ones must update before playing
//   npm run app-version -- android 1.0.8 --minimum none  no version has to update any more
//   --store-url <address> sends the Update button elsewhere than the Play Store page
//   (--store-url none: back to that page)
//
// Without --minimum or --store-url, what was set before stays.
const path = require('path');

// The settings in backend/.env count wherever it is started from (the Godot tests start it
// from godot/); a DATABASE_URL already set still comes first
process.chdir(path.join(__dirname, '..', '..'));
const db = require('./db');
const AppRelease = require('../models/AppRelease');

const USAGE = 'Usage: npm run app-version -- android <version> [--minimum <version> | --minimum none] [--store-url <address> | --store-url none]';

// The words, and the value after each --option (also written --option=value)
const readArguments = (list) => {
  const words = [];
  const options = {};
  for (let i = 0; i < list.length; i++) {
    const match = list[i].match(/^--([a-z-]+)(?:=(.*))?$/);
    if (!match) words.push(list[i]);
    else if (match[2] !== undefined) options[match[1]] = match[2];
    else options[match[1]] = list[++i];
  }
  return { words, options };
};

const describe = (release) => {
  const oldest = release.minimumVersion ? `older than ${release.minimumVersion} must update` : 'every version may play';
  return `${release.platform}: latest ${release.latestVersion}, ${oldest}; Update opens ${release.storeUrl}`;
};

const run = async () => {
  await AppRelease.ensureSchema();
  const { words, options } = readArguments(process.argv.slice(2));
  if (words.length === 0) {
    for (const platform of AppRelease.PLATFORMS) {
      const release = await AppRelease.find(platform);
      console.log(release ? describe(release) : `${platform}: nothing announced, nobody is asked to update`);
    }
    return 0;
  }

  const [platform, latestVersion] = words;
  const unknown = Object.keys(options).filter((name) => !['minimum', 'store-url'].includes(name));
  if (words.length !== 2 || !AppRelease.PLATFORMS.includes(platform) || unknown.length > 0 ||
      Object.values(options).some((value) => value === undefined)) {
    console.error(USAGE);
    return 1;
  }

  const current = await AppRelease.find(platform);
  let minimumVersion = current ? current.minimumVersion : null;
  if (options.minimum !== undefined) minimumVersion = options.minimum === 'none' ? null : options.minimum;
  let storeUrl; // undefined: keep the one named before
  if (options['store-url'] !== undefined) storeUrl = options['store-url'] === 'none' ? null : options['store-url'];

  await AppRelease.set(platform, { latestVersion, minimumVersion, storeUrl });
  console.log(`✅ ${describe(await AppRelease.find(platform))}`);
  console.log('   The apps see it within a minute.');
  return 0;
};

run()
  .then((code) => { process.exitCode = code; })
  .catch((error) => {
    console.error('❌ Failed to announce the version:', error.message);
    process.exitCode = 1;
  })
  .finally(() => db.pool.end());
