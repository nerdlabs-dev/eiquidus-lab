const { execSync } = require('child_process');
const fs = require('fs');
const argument = (process.argv[2] != null && process.argv[2] != '' && (process.argv[2] == 'explorer-only' || process.argv[2] == 'dependencies-only') ? process.argv[2] : '');
const settings = require('../lib/settings');
let reloadWebserver = false;

function exit() {
  console.log('Explorer update complete');
  process.exit(0);
}

function init_database(cb) {
  // compile scss to css
  execSync('node ./scripts/compile_css.js', {stdio : 'inherit'});

  const db = require('../lib/database');

  // connect to mongo database
  db.connect(null, function() {
    // initialize the database
    db.initialize_data_startup(function() {
      // finish the database init
      return cb(null);
    });
  });
}

// check if the script should check for code updates
if (argument == '' || argument == 'explorer-only') {
  // check if the .git directory and .git/refs/heads/master file exist
  if (fs.existsSync('./.git') && fs.existsSync('./.git/refs/heads/master')) {
    // get the current commit hash
    var commit = fs.readFileSync('./.git/refs/heads/master');

    // update to newest explorer source
    console.log(`${settings.localization.downloading_newest_explorer_code}.. ${settings.localization.please_wait}..\n`);

    try {
      console.log('Git response:');
      execSync('git pull', {stdio : 'inherit'});

      // get the current commit hash to see if it has changed
      var new_commit = fs.readFileSync('./.git/refs/heads/master');

      // check if the commit values are the same
      if (new_commit.toString() == commit.toString()) {
        // explorer code was already up-to-date
        console.log('\nExplorer code is already up-to-date');
      } else {
        console.log('\nExplorer code successfully updated');
        reloadWebserver = true;
      }
    } catch(err) {
      console.log('\nError updating explorer code. Maybe git is not installed globally or you made some custom changes to the explorer code?');
    }
  } else {
    console.log('WARNING: Explorer code not cloned from github and cannot be automatically updated!');
    console.log('Skipping explorer code update');
  }

  // check if this was an explorer-only update
  if (argument == 'explorer-only') {
    // add a new line for better spacing
    console.log('');
  }
}

// check if the script should check for outdated dependencies
if (argument == '' || argument == 'dependencies-only') {
  var outdatedPkgs = null;

  // check for outdated packages
  try {
    console.log(`${(argument == 'dependencies-only' ? '' : '\n')}${settings.localization.check_outdated_packages}.. ${settings.localization.please_wait}..`);
    execSync('npm outdated');

    // all packages are up-to-date
    console.log('\nAll explorer packages are up-to-date');
  } catch (err) {
    outdatedPkgs = err.stdout.toString().trim();
  }

  // add a new line for better spacing
  console.log('');

  // check if there were any outdated packages
  if (outdatedPkgs != null) {
    // update npm modules to latest versions according to package.json rules
    console.log(`${settings.localization.updating_explorer_packages}.. ${settings.localization.please_wait}..\n`);
    execSync('npm update');

    // check for outdated packages (again)
    try {
      execSync('npm outdated');

      // all packages are up-to-date
      console.log('All explorer packages are up-to-date\n');
      reloadWebserver = true;
    } catch (err) {
      console.log(`The following packages are still out-of-date:\n${err.stdout.toString().trim()}\n`);

      // check if any of the packages were updated
      if (err.stdout.toString().trim() == outdatedPkgs)
        reloadWebserver = true;
    }
  }
}

// check if the web server should be reloaded
if (reloadWebserver == true) {
  console.log(`${settings.localization.checking_webserver_running}.. ${settings.localization.please_wait}..\n`);

  // the explorer is started by hand (npm start, or scripts/explorer.sh), not
  // by pm2 or forever: ask a running explorer to restart itself
  const request = require('postman-request');

  request({uri: `http://localhost:${settings.webserver.port}/system/restartexplorer`, timeout: 1000}, function (error, response, summary) {
    // check if there was an error
    if (error != null) {
      console.log('Webserver is not runnning\n');

      // finish the script
      exit();
    } else {
      // compile css and initialize database
      init_database(function() {
        console.log(`\n${settings.localization.reloading_explorer}.. ${settings.localization.please_wait}..\n`);

        // finish the script
        exit();
      });
    }
  });
} else {
  // finish the script
  exit();
}