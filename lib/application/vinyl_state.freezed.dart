// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of 'vinyl_state.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$VinylState {

 LibrarySnapshot get library; PlaybackFrame get playback; List<Track> get queue; bool get busy; String? get notice; String get query; String get genre; LibraryView get view; String? get playlistId; TrackSort get sort; ThemeMode get theme; double get fontScale; double get rpm; bool get compact; bool get reduceMotion; bool get shuffle; RepeatMode get repeat; DateTime? get sleepUntil; List<double> get eqFrequencies; List<double> get eqGains; List<double> get waveform; bool get crossfadeAvailable; int get crossfadeSeconds;
/// Create a copy of VinylState
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$VinylStateCopyWith<VinylState> get copyWith => _$VinylStateCopyWithImpl<VinylState>(this as VinylState, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is VinylState&&(identical(other.library, library) || other.library == library)&&(identical(other.playback, playback) || other.playback == playback)&&const DeepCollectionEquality().equals(other.queue, queue)&&(identical(other.busy, busy) || other.busy == busy)&&(identical(other.notice, notice) || other.notice == notice)&&(identical(other.query, query) || other.query == query)&&(identical(other.genre, genre) || other.genre == genre)&&(identical(other.view, view) || other.view == view)&&(identical(other.playlistId, playlistId) || other.playlistId == playlistId)&&(identical(other.sort, sort) || other.sort == sort)&&(identical(other.theme, theme) || other.theme == theme)&&(identical(other.fontScale, fontScale) || other.fontScale == fontScale)&&(identical(other.rpm, rpm) || other.rpm == rpm)&&(identical(other.compact, compact) || other.compact == compact)&&(identical(other.reduceMotion, reduceMotion) || other.reduceMotion == reduceMotion)&&(identical(other.shuffle, shuffle) || other.shuffle == shuffle)&&(identical(other.repeat, repeat) || other.repeat == repeat)&&(identical(other.sleepUntil, sleepUntil) || other.sleepUntil == sleepUntil)&&const DeepCollectionEquality().equals(other.eqFrequencies, eqFrequencies)&&const DeepCollectionEquality().equals(other.eqGains, eqGains)&&const DeepCollectionEquality().equals(other.waveform, waveform)&&(identical(other.crossfadeAvailable, crossfadeAvailable) || other.crossfadeAvailable == crossfadeAvailable)&&(identical(other.crossfadeSeconds, crossfadeSeconds) || other.crossfadeSeconds == crossfadeSeconds));
}


@override
int get hashCode => Object.hashAll([runtimeType,library,playback,const DeepCollectionEquality().hash(queue),busy,notice,query,genre,view,playlistId,sort,theme,fontScale,rpm,compact,reduceMotion,shuffle,repeat,sleepUntil,const DeepCollectionEquality().hash(eqFrequencies),const DeepCollectionEquality().hash(eqGains),const DeepCollectionEquality().hash(waveform),crossfadeAvailable,crossfadeSeconds]);

@override
String toString() {
  return 'VinylState(library: $library, playback: $playback, queue: $queue, busy: $busy, notice: $notice, query: $query, genre: $genre, view: $view, playlistId: $playlistId, sort: $sort, theme: $theme, fontScale: $fontScale, rpm: $rpm, compact: $compact, reduceMotion: $reduceMotion, shuffle: $shuffle, repeat: $repeat, sleepUntil: $sleepUntil, eqFrequencies: $eqFrequencies, eqGains: $eqGains, waveform: $waveform, crossfadeAvailable: $crossfadeAvailable, crossfadeSeconds: $crossfadeSeconds)';
}


}

/// @nodoc
abstract mixin class $VinylStateCopyWith<$Res>  {
  factory $VinylStateCopyWith(VinylState value, $Res Function(VinylState) _then) = _$VinylStateCopyWithImpl;
@useResult
$Res call({
 LibrarySnapshot library, PlaybackFrame playback, List<Track> queue, bool busy, String? notice, String query, String genre, LibraryView view, String? playlistId, TrackSort sort, ThemeMode theme, double fontScale, double rpm, bool compact, bool reduceMotion, bool shuffle, RepeatMode repeat, DateTime? sleepUntil, List<double> eqFrequencies, List<double> eqGains, List<double> waveform, bool crossfadeAvailable, int crossfadeSeconds
});




}
/// @nodoc
class _$VinylStateCopyWithImpl<$Res>
    implements $VinylStateCopyWith<$Res> {
  _$VinylStateCopyWithImpl(this._self, this._then);

  final VinylState _self;
  final $Res Function(VinylState) _then;

/// Create a copy of VinylState
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? library = null,Object? playback = null,Object? queue = null,Object? busy = null,Object? notice = freezed,Object? query = null,Object? genre = null,Object? view = null,Object? playlistId = freezed,Object? sort = null,Object? theme = null,Object? fontScale = null,Object? rpm = null,Object? compact = null,Object? reduceMotion = null,Object? shuffle = null,Object? repeat = null,Object? sleepUntil = freezed,Object? eqFrequencies = null,Object? eqGains = null,Object? waveform = null,Object? crossfadeAvailable = null,Object? crossfadeSeconds = null,}) {
  return _then(_self.copyWith(
library: null == library ? _self.library : library // ignore: cast_nullable_to_non_nullable
as LibrarySnapshot,playback: null == playback ? _self.playback : playback // ignore: cast_nullable_to_non_nullable
as PlaybackFrame,queue: null == queue ? _self.queue : queue // ignore: cast_nullable_to_non_nullable
as List<Track>,busy: null == busy ? _self.busy : busy // ignore: cast_nullable_to_non_nullable
as bool,notice: freezed == notice ? _self.notice : notice // ignore: cast_nullable_to_non_nullable
as String?,query: null == query ? _self.query : query // ignore: cast_nullable_to_non_nullable
as String,genre: null == genre ? _self.genre : genre // ignore: cast_nullable_to_non_nullable
as String,view: null == view ? _self.view : view // ignore: cast_nullable_to_non_nullable
as LibraryView,playlistId: freezed == playlistId ? _self.playlistId : playlistId // ignore: cast_nullable_to_non_nullable
as String?,sort: null == sort ? _self.sort : sort // ignore: cast_nullable_to_non_nullable
as TrackSort,theme: null == theme ? _self.theme : theme // ignore: cast_nullable_to_non_nullable
as ThemeMode,fontScale: null == fontScale ? _self.fontScale : fontScale // ignore: cast_nullable_to_non_nullable
as double,rpm: null == rpm ? _self.rpm : rpm // ignore: cast_nullable_to_non_nullable
as double,compact: null == compact ? _self.compact : compact // ignore: cast_nullable_to_non_nullable
as bool,reduceMotion: null == reduceMotion ? _self.reduceMotion : reduceMotion // ignore: cast_nullable_to_non_nullable
as bool,shuffle: null == shuffle ? _self.shuffle : shuffle // ignore: cast_nullable_to_non_nullable
as bool,repeat: null == repeat ? _self.repeat : repeat // ignore: cast_nullable_to_non_nullable
as RepeatMode,sleepUntil: freezed == sleepUntil ? _self.sleepUntil : sleepUntil // ignore: cast_nullable_to_non_nullable
as DateTime?,eqFrequencies: null == eqFrequencies ? _self.eqFrequencies : eqFrequencies // ignore: cast_nullable_to_non_nullable
as List<double>,eqGains: null == eqGains ? _self.eqGains : eqGains // ignore: cast_nullable_to_non_nullable
as List<double>,waveform: null == waveform ? _self.waveform : waveform // ignore: cast_nullable_to_non_nullable
as List<double>,crossfadeAvailable: null == crossfadeAvailable ? _self.crossfadeAvailable : crossfadeAvailable // ignore: cast_nullable_to_non_nullable
as bool,crossfadeSeconds: null == crossfadeSeconds ? _self.crossfadeSeconds : crossfadeSeconds // ignore: cast_nullable_to_non_nullable
as int,
  ));
}

}


/// Adds pattern-matching-related methods to [VinylState].
extension VinylStatePatterns on VinylState {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _VinylState value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _VinylState() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _VinylState value)  $default,){
final _that = this;
switch (_that) {
case _VinylState():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _VinylState value)?  $default,){
final _that = this;
switch (_that) {
case _VinylState() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( LibrarySnapshot library,  PlaybackFrame playback,  List<Track> queue,  bool busy,  String? notice,  String query,  String genre,  LibraryView view,  String? playlistId,  TrackSort sort,  ThemeMode theme,  double fontScale,  double rpm,  bool compact,  bool reduceMotion,  bool shuffle,  RepeatMode repeat,  DateTime? sleepUntil,  List<double> eqFrequencies,  List<double> eqGains,  List<double> waveform,  bool crossfadeAvailable,  int crossfadeSeconds)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _VinylState() when $default != null:
return $default(_that.library,_that.playback,_that.queue,_that.busy,_that.notice,_that.query,_that.genre,_that.view,_that.playlistId,_that.sort,_that.theme,_that.fontScale,_that.rpm,_that.compact,_that.reduceMotion,_that.shuffle,_that.repeat,_that.sleepUntil,_that.eqFrequencies,_that.eqGains,_that.waveform,_that.crossfadeAvailable,_that.crossfadeSeconds);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( LibrarySnapshot library,  PlaybackFrame playback,  List<Track> queue,  bool busy,  String? notice,  String query,  String genre,  LibraryView view,  String? playlistId,  TrackSort sort,  ThemeMode theme,  double fontScale,  double rpm,  bool compact,  bool reduceMotion,  bool shuffle,  RepeatMode repeat,  DateTime? sleepUntil,  List<double> eqFrequencies,  List<double> eqGains,  List<double> waveform,  bool crossfadeAvailable,  int crossfadeSeconds)  $default,) {final _that = this;
switch (_that) {
case _VinylState():
return $default(_that.library,_that.playback,_that.queue,_that.busy,_that.notice,_that.query,_that.genre,_that.view,_that.playlistId,_that.sort,_that.theme,_that.fontScale,_that.rpm,_that.compact,_that.reduceMotion,_that.shuffle,_that.repeat,_that.sleepUntil,_that.eqFrequencies,_that.eqGains,_that.waveform,_that.crossfadeAvailable,_that.crossfadeSeconds);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( LibrarySnapshot library,  PlaybackFrame playback,  List<Track> queue,  bool busy,  String? notice,  String query,  String genre,  LibraryView view,  String? playlistId,  TrackSort sort,  ThemeMode theme,  double fontScale,  double rpm,  bool compact,  bool reduceMotion,  bool shuffle,  RepeatMode repeat,  DateTime? sleepUntil,  List<double> eqFrequencies,  List<double> eqGains,  List<double> waveform,  bool crossfadeAvailable,  int crossfadeSeconds)?  $default,) {final _that = this;
switch (_that) {
case _VinylState() when $default != null:
return $default(_that.library,_that.playback,_that.queue,_that.busy,_that.notice,_that.query,_that.genre,_that.view,_that.playlistId,_that.sort,_that.theme,_that.fontScale,_that.rpm,_that.compact,_that.reduceMotion,_that.shuffle,_that.repeat,_that.sleepUntil,_that.eqFrequencies,_that.eqGains,_that.waveform,_that.crossfadeAvailable,_that.crossfadeSeconds);case _:
  return null;

}
}

}

/// @nodoc


class _VinylState extends VinylState {
  const _VinylState({this.library = const LibrarySnapshot(), this.playback = const PlaybackFrame(), final  List<Track> queue = const <Track>[], this.busy = false, this.notice, this.query = '', this.genre = '', this.view = LibraryView.all, this.playlistId, this.sort = TrackSort.title, this.theme = ThemeMode.light, this.fontScale = 1.0, this.rpm = 33.333, this.compact = false, this.reduceMotion = false, this.shuffle = false, this.repeat = RepeatMode.off, this.sleepUntil, final  List<double> eqFrequencies = const <double>[], final  List<double> eqGains = const <double>[], final  List<double> waveform = const <double>[], this.crossfadeAvailable = false, this.crossfadeSeconds = 0}): _queue = queue,_eqFrequencies = eqFrequencies,_eqGains = eqGains,_waveform = waveform,super._();
  

@override@JsonKey() final  LibrarySnapshot library;
@override@JsonKey() final  PlaybackFrame playback;
 final  List<Track> _queue;
@override@JsonKey() List<Track> get queue {
  if (_queue is EqualUnmodifiableListView) return _queue;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_queue);
}

@override@JsonKey() final  bool busy;
@override final  String? notice;
@override@JsonKey() final  String query;
@override@JsonKey() final  String genre;
@override@JsonKey() final  LibraryView view;
@override final  String? playlistId;
@override@JsonKey() final  TrackSort sort;
@override@JsonKey() final  ThemeMode theme;
@override@JsonKey() final  double fontScale;
@override@JsonKey() final  double rpm;
@override@JsonKey() final  bool compact;
@override@JsonKey() final  bool reduceMotion;
@override@JsonKey() final  bool shuffle;
@override@JsonKey() final  RepeatMode repeat;
@override final  DateTime? sleepUntil;
 final  List<double> _eqFrequencies;
@override@JsonKey() List<double> get eqFrequencies {
  if (_eqFrequencies is EqualUnmodifiableListView) return _eqFrequencies;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_eqFrequencies);
}

 final  List<double> _eqGains;
@override@JsonKey() List<double> get eqGains {
  if (_eqGains is EqualUnmodifiableListView) return _eqGains;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_eqGains);
}

 final  List<double> _waveform;
@override@JsonKey() List<double> get waveform {
  if (_waveform is EqualUnmodifiableListView) return _waveform;
  // ignore: implicit_dynamic_type
  return EqualUnmodifiableListView(_waveform);
}

@override@JsonKey() final  bool crossfadeAvailable;
@override@JsonKey() final  int crossfadeSeconds;

/// Create a copy of VinylState
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$VinylStateCopyWith<_VinylState> get copyWith => __$VinylStateCopyWithImpl<_VinylState>(this, _$identity);



@override
bool operator ==(Object other) {
  return identical(this, other) || (other.runtimeType == runtimeType&&other is _VinylState&&(identical(other.library, library) || other.library == library)&&(identical(other.playback, playback) || other.playback == playback)&&const DeepCollectionEquality().equals(other._queue, _queue)&&(identical(other.busy, busy) || other.busy == busy)&&(identical(other.notice, notice) || other.notice == notice)&&(identical(other.query, query) || other.query == query)&&(identical(other.genre, genre) || other.genre == genre)&&(identical(other.view, view) || other.view == view)&&(identical(other.playlistId, playlistId) || other.playlistId == playlistId)&&(identical(other.sort, sort) || other.sort == sort)&&(identical(other.theme, theme) || other.theme == theme)&&(identical(other.fontScale, fontScale) || other.fontScale == fontScale)&&(identical(other.rpm, rpm) || other.rpm == rpm)&&(identical(other.compact, compact) || other.compact == compact)&&(identical(other.reduceMotion, reduceMotion) || other.reduceMotion == reduceMotion)&&(identical(other.shuffle, shuffle) || other.shuffle == shuffle)&&(identical(other.repeat, repeat) || other.repeat == repeat)&&(identical(other.sleepUntil, sleepUntil) || other.sleepUntil == sleepUntil)&&const DeepCollectionEquality().equals(other._eqFrequencies, _eqFrequencies)&&const DeepCollectionEquality().equals(other._eqGains, _eqGains)&&const DeepCollectionEquality().equals(other._waveform, _waveform)&&(identical(other.crossfadeAvailable, crossfadeAvailable) || other.crossfadeAvailable == crossfadeAvailable)&&(identical(other.crossfadeSeconds, crossfadeSeconds) || other.crossfadeSeconds == crossfadeSeconds));
}


@override
int get hashCode => Object.hashAll([runtimeType,library,playback,const DeepCollectionEquality().hash(_queue),busy,notice,query,genre,view,playlistId,sort,theme,fontScale,rpm,compact,reduceMotion,shuffle,repeat,sleepUntil,const DeepCollectionEquality().hash(_eqFrequencies),const DeepCollectionEquality().hash(_eqGains),const DeepCollectionEquality().hash(_waveform),crossfadeAvailable,crossfadeSeconds]);

@override
String toString() {
  return 'VinylState(library: $library, playback: $playback, queue: $queue, busy: $busy, notice: $notice, query: $query, genre: $genre, view: $view, playlistId: $playlistId, sort: $sort, theme: $theme, fontScale: $fontScale, rpm: $rpm, compact: $compact, reduceMotion: $reduceMotion, shuffle: $shuffle, repeat: $repeat, sleepUntil: $sleepUntil, eqFrequencies: $eqFrequencies, eqGains: $eqGains, waveform: $waveform, crossfadeAvailable: $crossfadeAvailable, crossfadeSeconds: $crossfadeSeconds)';
}


}

/// @nodoc
abstract mixin class _$VinylStateCopyWith<$Res> implements $VinylStateCopyWith<$Res> {
  factory _$VinylStateCopyWith(_VinylState value, $Res Function(_VinylState) _then) = __$VinylStateCopyWithImpl;
@override @useResult
$Res call({
 LibrarySnapshot library, PlaybackFrame playback, List<Track> queue, bool busy, String? notice, String query, String genre, LibraryView view, String? playlistId, TrackSort sort, ThemeMode theme, double fontScale, double rpm, bool compact, bool reduceMotion, bool shuffle, RepeatMode repeat, DateTime? sleepUntil, List<double> eqFrequencies, List<double> eqGains, List<double> waveform, bool crossfadeAvailable, int crossfadeSeconds
});




}
/// @nodoc
class __$VinylStateCopyWithImpl<$Res>
    implements _$VinylStateCopyWith<$Res> {
  __$VinylStateCopyWithImpl(this._self, this._then);

  final _VinylState _self;
  final $Res Function(_VinylState) _then;

/// Create a copy of VinylState
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? library = null,Object? playback = null,Object? queue = null,Object? busy = null,Object? notice = freezed,Object? query = null,Object? genre = null,Object? view = null,Object? playlistId = freezed,Object? sort = null,Object? theme = null,Object? fontScale = null,Object? rpm = null,Object? compact = null,Object? reduceMotion = null,Object? shuffle = null,Object? repeat = null,Object? sleepUntil = freezed,Object? eqFrequencies = null,Object? eqGains = null,Object? waveform = null,Object? crossfadeAvailable = null,Object? crossfadeSeconds = null,}) {
  return _then(_VinylState(
library: null == library ? _self.library : library // ignore: cast_nullable_to_non_nullable
as LibrarySnapshot,playback: null == playback ? _self.playback : playback // ignore: cast_nullable_to_non_nullable
as PlaybackFrame,queue: null == queue ? _self._queue : queue // ignore: cast_nullable_to_non_nullable
as List<Track>,busy: null == busy ? _self.busy : busy // ignore: cast_nullable_to_non_nullable
as bool,notice: freezed == notice ? _self.notice : notice // ignore: cast_nullable_to_non_nullable
as String?,query: null == query ? _self.query : query // ignore: cast_nullable_to_non_nullable
as String,genre: null == genre ? _self.genre : genre // ignore: cast_nullable_to_non_nullable
as String,view: null == view ? _self.view : view // ignore: cast_nullable_to_non_nullable
as LibraryView,playlistId: freezed == playlistId ? _self.playlistId : playlistId // ignore: cast_nullable_to_non_nullable
as String?,sort: null == sort ? _self.sort : sort // ignore: cast_nullable_to_non_nullable
as TrackSort,theme: null == theme ? _self.theme : theme // ignore: cast_nullable_to_non_nullable
as ThemeMode,fontScale: null == fontScale ? _self.fontScale : fontScale // ignore: cast_nullable_to_non_nullable
as double,rpm: null == rpm ? _self.rpm : rpm // ignore: cast_nullable_to_non_nullable
as double,compact: null == compact ? _self.compact : compact // ignore: cast_nullable_to_non_nullable
as bool,reduceMotion: null == reduceMotion ? _self.reduceMotion : reduceMotion // ignore: cast_nullable_to_non_nullable
as bool,shuffle: null == shuffle ? _self.shuffle : shuffle // ignore: cast_nullable_to_non_nullable
as bool,repeat: null == repeat ? _self.repeat : repeat // ignore: cast_nullable_to_non_nullable
as RepeatMode,sleepUntil: freezed == sleepUntil ? _self.sleepUntil : sleepUntil // ignore: cast_nullable_to_non_nullable
as DateTime?,eqFrequencies: null == eqFrequencies ? _self._eqFrequencies : eqFrequencies // ignore: cast_nullable_to_non_nullable
as List<double>,eqGains: null == eqGains ? _self._eqGains : eqGains // ignore: cast_nullable_to_non_nullable
as List<double>,waveform: null == waveform ? _self._waveform : waveform // ignore: cast_nullable_to_non_nullable
as List<double>,crossfadeAvailable: null == crossfadeAvailable ? _self.crossfadeAvailable : crossfadeAvailable // ignore: cast_nullable_to_non_nullable
as bool,crossfadeSeconds: null == crossfadeSeconds ? _self.crossfadeSeconds : crossfadeSeconds // ignore: cast_nullable_to_non_nullable
as int,
  ));
}


}

// dart format on
