# Cordova Demo-App
Demonstrates how to use the JumioMobileSDK plugin.

## Prerequisites
* Cordova CLI 13.0.0
* NodeJS 26.8.2

## Hooks

### Android specific hook
Currently, we need the add a `after_prepare` hook in the `config.xml` Android platform section, to modify the Java version of the build gradle. This script is located in the `scripts` folder, called `buildGradleEdit.js`.

## Usage
```
cordova plugin add --link ../
cordova platform add android && cordova prepare android
cordova platform add ios && cordova prepare ios
```
**_DISCLAIMER:_** The `platform add` and `prepare` commands need to be called separately due to Cordova limitations.

## Run the application
```
cordova run android
# OR
cordova run ios --noprepare
```
**_DISCLAIMER:_** For devices with iOS 17+ the application can only be run from XCode due to Cordova limitations.
