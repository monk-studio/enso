import { FlashList } from '@shopify/flash-list';
import { memo } from 'react';
import { FlatList, PlatformColor, StyleSheet, Text, View } from 'react-native';
import { songs, type Song } from '../shared/songs';

const all = songs();

const Row = memo(({ song }: { song: Song }) => (
  <View style={styles.row}>
    <View style={[styles.tile, { backgroundColor: song.color }]}>
      <Text style={styles.letter}>{song.letter}</Text>
    </View>
    <View style={styles.names}>
      <Text style={styles.title} numberOfLines={1}>{song.title}</Text>
      <Text style={styles.small} numberOfLines={1}>{song.artist}</Text>
    </View>
    <Text style={styles.small}>{song.time}</Text>
  </View>
));

const renderItem = ({ item }: { item: Song }) => <Row song={item} />;
const keyExtractor = (song: Song) => String(song.id);
const getItemLayout = (_: unknown, index: number) => ({ length: 64, offset: 64 * index, index });

// What each list's own documentation recommends for rows that are all equally high
export default function App({ list }: { list?: string }) {
  return list === 'flash' ? (
    <FlashList data={all} renderItem={renderItem} keyExtractor={keyExtractor} contentInsetAdjustmentBehavior="automatic" />
  ) : (
    <FlatList data={all} renderItem={renderItem} keyExtractor={keyExtractor} getItemLayout={getItemLayout} initialNumToRender={14} contentInsetAdjustmentBehavior="automatic" />
  );
}

const styles = StyleSheet.create({
  row: { height: 64, paddingHorizontal: 16, flexDirection: 'row', alignItems: 'center', gap: 12, backgroundColor: PlatformColor('systemBackground') },
  tile: { width: 44, height: 44, borderRadius: 8, alignItems: 'center', justifyContent: 'center' },
  letter: { fontSize: 17, fontWeight: '600', color: '#FFFFFF' },
  names: { flex: 1, gap: 2 },
  title: { fontSize: 17, color: PlatformColor('label') },
  small: { fontSize: 13, color: PlatformColor('secondaryLabel') },
});
