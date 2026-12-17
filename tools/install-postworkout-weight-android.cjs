const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto'),cp=require('node:child_process');
const root=path.resolve(__dirname,'..'),out=path.join(root,'build/postworkout-weight-20261208/phone'),adb='C:/Users/Ngzhe/AppData/Local/Android/sdk/platform-tools/adb.exe',device='7c4cbff',pkg='com.zyang.gainpath';
const apk=path.join(root,'build/postworkout-weight-20261208/mobile/gainpath-postworkout-weight-debug.apk');
const hash=b=>crypto.createHash('sha256').update(b).digest('hex');
const run=(...args)=>cp.execFileSync(adb,['-s',device,...args],{windowsHide:true,maxBuffer:128*1024*1024});
const installed=()=>run('shell','pm','path',pkg).toString().trim().replace(/^package:/,'');
const identity=()=>{const s=run('shell','dumpsys','package',pkg).toString();return{uid:s.match(/userId=(\d+)/)?.[1],dataDir:s.match(/dataDir=(\S+)/)?.[1],firstInstall:s.match(/firstInstallTime=([^\r\n]+)/)?.[1],version:s.match(/versionName=(\S+)/)?.[1]}};
function records(){const value=run('shell',`run-as ${pkg} find files shared_prefs -type f -exec sha256sum {} ';'`).toString().split(/\r?\n/).filter(s=>/^[a-f0-9]{64}\s+/.test(s)).sort().join('\n');if(!value)throw Error('No stored data was inventoried');return value;}
function main(){
 if(hash(fs.readFileSync(apk))!=='7abf72ab4a40faa8745a122ed9cfc09d556fb75f9a22e52895281f24997d45e4')throw Error('Candidate APK changed');
 const focus=run('shell','dumpsys','window').toString().split(/\r?\n/).filter(s=>/mCurrentFocus=|mFocusedApp=/.test(s)).join('\n');
 if(!/AOD|com\.miui\.home|launcher/i.test(focus))throw Error('Phone is not on its idle home/lock screen; do not interrupt it');
 fs.mkdirSync(out,{recursive:true});if(fs.existsSync(path.join(out,'before.json')))throw Error('Preserve existing installation evidence');
 const before=identity(),previousPath=installed();if(!/^\/data\/app\/[^\r\n]+\/base\.apk$/.test(previousPath))throw Error('Unexpected installed APK path');
 run('pull',previousPath,path.join(out,'previous.apk'));const previous=fs.readFileSync(path.join(out,'previous.apk'));
 const saved=records();fs.writeFileSync(path.join(out,'records-before.sha256'),saved);
 fs.writeFileSync(path.join(out,'before.json'),JSON.stringify({identity:before,sha256:hash(previous),focus,recordFiles:saved.split('\n').filter(Boolean).length},null,2));
 const install=run('install','-r',apk).toString();fs.writeFileSync(path.join(out,'install.txt'),install);if(!install.includes('Success'))throw Error('Installation did not succeed');
 const after=identity();run('pull',installed(),path.join(out,'installed.apk'));const actual=hash(fs.readFileSync(path.join(out,'installed.apk'))),afterRecords=records();fs.writeFileSync(path.join(out,'records-after.sha256'),afterRecords);
 const preserved=JSON.stringify(before)===JSON.stringify(after),unchanged=saved===afterRecords;
 const result={at:new Date().toISOString(),device,installedSha256:actual,identityBefore:before,identityAfter:after,identityPreserved:preserved,storedFilesUnchanged:unchanged,storedFileCount:saved.split('\n').filter(Boolean).length,previousApkPreserved:true};
 fs.writeFileSync(path.join(out,'verification.json'),JSON.stringify(result,null,2));
 if(!preserved||!unchanged||actual!==hash(fs.readFileSync(apk)))throw Error('Post-install verification mismatch; review retained evidence before continuing');
 const launch=run('shell','am','start','-W','-n',pkg+'/.MainActivity').toString();fs.writeFileSync(path.join(out,'launch.txt'),launch);if(!launch.includes('Status: ok'))throw Error('Android launch not confirmed');
 console.log(JSON.stringify({...result,launch:'OK'}));
}
try{main()}catch(e){console.error(e.message);process.exitCode=1}

