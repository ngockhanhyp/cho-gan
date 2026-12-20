import 'package:supabase_flutter/supabase_flutter.dart';

/// A marketplace listing (public.listings). A typed view over the row, so
/// screens can move from raw maps to fields one step at a time.
class Listing {
  const Listing(this.row);
  final Map<String, dynamic> row;

  String get id => row['id'] as String;
  String? get ownerId => row['owner_id'] as String?;
  String get title => row['title'] as String? ?? '';
  int get price => (row['price'] as num?)?.toInt() ?? 0;
  String get category => row['category'] as String? ?? '';
  String get area => row['area'] as String? ?? '';
  String get status => row['status'] as String? ?? 'available';
  DateTime? get createdAt => DateTime.tryParse('${row['created_at'] ?? ''}');
  bool get isGift => price == 0 || category == 'Cho tặng';
  bool get handledByPassy => row['handled_by_passy'] == true;
}

/// One page request for the market feed.
class MarketQuery {
  const MarketQuery({this.areas, this.term = '', this.kind = '', this.saleMode = '', this.sort = ''});

  /// Area labels to match, or null for the whole country.
  final List<String>? areas;
  final String term;

  /// A category, or empty for all.
  final String kind;

  /// 'gift', 'sale' or empty for both.
  final String saleMode;

  /// 'low' (cheapest first), 'high' (most expensive first), 'newest', or
  /// empty: best match first when there is a search term, otherwise newest.
  final String sort;
}

/// Every listing and favorite query the marketplace screens make.
class ListingRepository {
  ListingRepository(this._client);
  final SupabaseClient _client;

  /// One page of the feed with map pins attached. With a search term rows
  /// carry `_score` (higher is a closer match; near matches with a typo are
  /// included). Pass the last row of the previous page as [after] to continue.
  Future<List<Map<String, dynamic>>> marketPage(MarketQuery query,
      {Map<String, dynamic>? after, int size = 60}) async {
    final result = await _client.rpc('market_feed', params: {
      'areas': query.areas,
      'term': query.term.trim(),
      'kind': query.kind,
      'sale_mode': query.saleMode,
      'before_at': after?['created_at'],
      'before_id': after?['id'],
      'page_size': size,
      'sort': query.sort,
      'before_price': after?['price'],
      'before_score': after?['_score'],
    }) as List;
    return [for (final row in result) Map<String, dynamic>.from(row as Map)];
  }

  /// Listings near a point, closest first.
  Future<List<Map<String, dynamic>>> nearby(double lat, double lng,
      {int km = 10, String term = '', String kind = '', String saleMode = ''}) async {
    final result = await _client.rpc('nearby_market_listings', params: {
      'lat': lat, 'lng': lng, 'km': km,
      if (term.isNotEmpty) 'term': term,
      if (kind.isNotEmpty) 'kind': kind,
      if (saleMode.isNotEmpty) 'sale_mode': saleMode,
    }) as List;
    return [for (final row in result) Map<String, dynamic>.from(row as Map)];
  }

  Future<List<Map<String, dynamic>>> ownListings(String uid) =>
      _client.from('listings').select('*,profiles!owner_id(name)')
          .eq('owner_id', uid).order('created_at', ascending: false);

  Future<Set<String>> favoriteIds(String uid) async {
    final rows = await _client.from('favorites').select('listing_id').eq('user_id', uid);
    return {for (final row in rows) row['listing_id'] as String};
  }

  Future<bool> isFavorite(String uid, String listingId) async =>
      await _client.from('favorites').select('listing_id')
          .eq('user_id', uid).eq('listing_id', listingId).maybeSingle() != null;

  Future<void> setFavorite(String uid, String listingId, bool saved) async {
    if (saved) {
      await _client.from('favorites').upsert(
        {'user_id': uid, 'listing_id': listingId}, ignoreDuplicates: true);
    } else {
      await _client.from('favorites').delete().eq('user_id', uid).eq('listing_id', listingId);
    }
  }
}
