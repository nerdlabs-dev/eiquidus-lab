const settings = require('../lib/settings');
const minNodeVersionMajor = '20';
const minNodeVersionMinor = '19';
const minNodeVersionRevision = '0';

// get the nodejs version
let nodeVersion = process.version;
let nodeVersionMajor = '0';
let nodeVersionMinor = '0';
let nodeVersionRevision = '0';

// check if the nodejs version # is blank or a very long string as that would usually indicate a problem
if (nodeVersion != null && nodeVersion != '' && nodeVersion.length < 16) {
  // remove the 'v' from the beginning of the version string
  if (nodeVersion.indexOf('v') == 0)
    nodeVersion = nodeVersion.slice(1);

  // split node version string into major, minor and revision
  const splitVersion = nodeVersion.split('.');

  nodeVersionMajor = splitVersion[0];

  if (splitVersion.length > 1)
    nodeVersionMinor = splitVersion[1];

  if (splitVersion.length > 2)
    nodeVersionRevision = splitVersion[2];
}

// check if the installed nodejs is an older version than supported by the explorer
if (!(nodeVersionMajor > minNodeVersionMajor || (nodeVersionMajor == minNodeVersionMajor && (nodeVersionMinor > minNodeVersionMinor || (nodeVersionMinor == minNodeVersionMinor && nodeVersionRevision >= minNodeVersionRevision))))) {
  console.log(`Please install an updated version of nodejs.\n\nInstalled: ${nodeVersion}\nRequired:  ${minNodeVersionMajor}.${minNodeVersionMinor}.${minNodeVersionRevision}`);
  process.exit(1);
}

// compile the css and get the database ready, then exit; the website itself
// is started by "npm start" (or scripts/explorer.sh), never by pm2 or forever
(function() {
  const execSync = require('child_process').execSync;

  // compile scss to css
  execSync('node ./scripts/compile_css.js', {stdio : 'inherit'});

  const db = require('../lib/database');

  // connect to the mongo database
  db.connect(null, function() {
    // initialize the database
    db.initialize_data_startup(function() {
      // finished pre-loading
      process.exit(0);
    });
  });
})();
