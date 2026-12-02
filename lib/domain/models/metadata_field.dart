enum MetadataField {
  albumArtist('album_artist'),
  genre('genre'),
  date('date'),
  track('track'),
  disc('disc');

  const MetadataField(this.tag);

  final String tag;

  static Map<MetadataField, String> fromTags(Map<dynamic, dynamic> tags) => {
        for (final field in values)
          if (tags[field.tag] case final String value when value.isNotEmpty)
            field: value,
      };
}
