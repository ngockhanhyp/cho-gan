(() => {
  let ready;
  function maps(key) {
    if (window.google?.maps?.Map) return Promise.resolve();
    ready ??= new Promise((resolve, reject) => {
      const script = document.createElement('script');
      window.passyMapsReady = resolve;
      script.src = 'https://maps.googleapis.com/maps/api/js?' + new URLSearchParams({
        key, callback: 'passyMapsReady', loading: 'async', language: 'vi', region: 'VN',
      });
      script.onerror = () => { ready = undefined; script.remove(); reject(new Error('Map unavailable')); };
      document.head.append(script);
    });
    return ready;
  }

  window.passyLoadGoogleMaps = maps;
  window.passyPointMap = async (node, key, lat, lng, hasPoint, onPoint) => {
    await maps(key);
    node.style.width = node.style.height = '100%';
    const map = new google.maps.Map(node, {center: {lat, lng}, zoom: hasPoint ? 15 : 5,
      streetViewControl: false, fullscreenControl: false, mapTypeControl: false});
    const marker = new google.maps.Marker({map, draggable: true, position: hasPoint ? {lat, lng} : null});
    const drag = marker.addListener('dragend', e => {
      if (e.latLng) onPoint(e.latLng.lat(), e.latLng.lng());
    });
    const click = map.addListener('click', e => {
      if (e.latLng) onPoint(e.latLng.lat(), e.latLng.lng());
    });
    return (latitude, longitude) => {
      if (latitude === undefined) {
        click.remove();
        drag.remove();
        marker.setMap(null);
        return;
      }
      const position = {lat: latitude, lng: longitude};
      marker.setPosition(position);
      map.panTo(position);
      if (map.getZoom() < 12) map.setZoom(15);
    };
  };
})();

window.passyMarketArea = async (key, lat, lng) => {
  await window.passyLoadGoogleMaps(key);
  const reply = await new google.maps.Geocoder().geocode({location: {lat,lng}, language:'vi', region:'vn'});
  return JSON.stringify(reply.results.map(result => result.address_components));
};
window.passyListingsMap = async (node,key,lat,lng,zoom,points,onGroup,onMove,preview,fitPins) => {
  await window.passyLoadGoogleMaps(key);
  node.style.width=node.style.height='100%';
  if (preview) node.style.pointerEvents = 'none';
  const map = new google.maps.Map(node,{center:{lat,lng},zoom,streetViewControl:false,mapTypeControl:false,
    gestureHandling: preview ? 'none' : 'auto', disableDefaultUI: preview});
  const groups = JSON.parse(points);
  if (fitPins && groups.length > 1) {
    const bounds = new google.maps.LatLngBounds();
    groups.forEach(([latitude,longitude]) => bounds.extend({lat:latitude,lng:longitude}));
    map.fitBounds(bounds,{top:28,right:28,bottom:preview?76:28,left:28});
    google.maps.event.addListenerOnce(map,'idle',()=>{if (map.getZoom()>14) map.setZoom(14);});
  }
  const markers = groups.map(([lat,lng,count,imageUrl],i) => {
    const marker = new google.maps.Marker({
      map, position:{lat,lng},
      ...(imageUrl ? {icon:{url:imageUrl,scaledSize:new google.maps.Size(40,40)}} : {label:String(count)}),
    });
    marker.addListener('click',()=>onGroup(i));
    return marker;
  });
  const idle=map.addListener('idle',()=>{
    const center=map.getCenter(), bounds=map.getBounds();
    if(!preview && center && bounds) {
      const sw=bounds.getSouthWest(), ne=bounds.getNorthEast();
      onMove(center.lat(),center.lng(),sw.lat(),sw.lng(),ne.lat(),ne.lng(),map.getZoom());
    }
  });
  return () => {idle.remove(); markers.forEach(marker=>{google.maps.event.clearInstanceListeners(marker);marker.setMap(null);});};
};
