const { getDefaultConfig, mergeConfig } = require('@react-native/metro-config');

/**
 * Metro configuration
 * https://reactnative.dev/docs/metro
 *
 * @type {import('@react-native/metro-config').MetroConfig}
 */
// songs.ts is outside this folder
const config = { watchFolders: [require('path').resolve(__dirname, '../shared')] };

module.exports = mergeConfig(getDefaultConfig(__dirname), config);
