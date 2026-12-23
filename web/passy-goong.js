(() => {
  let loading;
  let webglRetryAt = 0;
  const cdn = 'https://cdn.jsdelivr.net/npm/@goongmaps/goong-js@1.0.9/dist/';

  function loadSdk() {
    if (window.goongjs?.Map) return Promise.resolve(window.goongjs);
    loading ??= new Promise((resolve, reject) => {
      const style = document.createElement('link');
      style.rel = 'stylesheet';
      style.href = cdn + 'goong-js.css';
      const script = document.createElement('script');
      script.src = cdn + 'goong-js.js';
      script.onload = () => window.goongjs?.Map
        ? resolve(window.goongjs)
        : fail();
      script.onerror = fail;
      function fail() {
        loading = undefined;
        style.remove();
        script.remove();
        reject(new Error('Goong SDK unavailable'));
      }
      document.head.append(style, script);
    });
    return loading;
  }

  async function createMap(node, key, lat, lng, zoom, preview = false) {
    if (Date.now() < webglRetryAt) throw new Error('Failed to initialize WebGL.');
    const sdk = await loadSdk();
    sdk.accessToken = key;
    const authenticate = url => {
      const resource = new URL(url, document.baseURI);
      if (resource.origin !== 'https://tiles.goong.io') return url;
      resource.searchParams.set('api_key', key);
      return resource.href;
    };
    node.style.width = node.style.height = '100%';
    if (preview) {
      node.style.pointerEvents = 'none';
      node.classList.add('passy-goong-preview');
    }
    let map;
    try {
      map = new sdk.Map({
      failIfMajorPerformanceCaveat: false,
      container: node,
      style: authenticate('https://tiles.goong.io/assets/goong_map_web.json'),
      transformRequest: url => ({url: authenticate(url)}),
      center: [lng, lat],
      zoom,
      maxZoom: 19,
      dragRotate: false,
      interactive: !preview,
    });
    } catch (error) {
      // Avoid repeatedly allocating contexts on unsupported or exhausted devices.
      if (/Failed to initialize WebGL/i.test(error.message)) webglRetryAt = Date.now() + 30000;
      throw error;
    }
    map.touchZoomRotate.disableRotation();
    const resize = new ResizeObserver(() => map.resize());
    resize.observe(node);
    const dispose = () => {
      resize.disconnect();
      map.remove();
    };
    try {
      await new Promise((resolve, reject) => {
        // 'load' waits for all tiles, fonts and sprites. On slower devices
        // a usable map can already be visible while one resource is pending.
        const timer = setTimeout(() => {
          // A styled map can be usable even if a glyph or remote tile is slow.
          if (map.isStyleLoaded?.() && map.areTilesLoaded?.()) finish();
          else finish(new Error('Goong map timed out'));
        }, 18000);
        let nextCheck = 0;
        function onRender() {
          if (performance.now() < nextCheck) return;
          nextCheck = performance.now() + 350;
          const middle = [node.clientWidth / 2, node.clientHeight / 2];
          if (map.queryRenderedFeatures(middle).length) finish();
        }
        function finish(error) {
          clearTimeout(timer);
          map.off('render', onRender);
          map.off('load', onLoad);
          map.off('error', onError);
          if (error) reject(error);
          else resolve();
        }
        const onLoad = () => finish();
        // A single missing tile or glyph must not discard the entire map.
        // A failed style or denied request still needs the fallback.
        const onError = event => {
          if (event.tile && ![401, 403].includes(event.error?.status)) return;
          finish(event.error || new Error('Goong map unavailable'));
        };
        map.on('render', onRender);
        map.on('load', onLoad);
        map.on('error', onError);
      });
    } catch (error) {
      dispose();
      throw error;
    }
    return { sdk, map, dispose };
  }

  window.passyGoongPointMap = async (node, key, lat, lng, hasPoint, onPoint) => {
    const { sdk, map, dispose } = await createMap(node, key, lat, lng, hasPoint ? 15 : 5);
    const marker = new sdk.Marker({color: '#ff6f32', draggable: true});
    marker.on('dragend', () => {
      const point = marker.getLngLat();
      onPoint(point.lat, point.lng);
    });
    if (hasPoint) marker.setLngLat([lng, lat]).addTo(map);
    map.on('click', ({lngLat}) => onPoint(lngLat.lat, lngLat.lng));
    return (latitude, longitude) => {
      if (latitude === undefined) {
        marker.remove();
        dispose();
        return;
      }
      const center = [longitude, latitude];
      marker.setLngLat(center).addTo(map);
      map.jumpTo({center, zoom: Math.max(map.getZoom(), 15)});
    };
  };

  window.passyGoongListingsMap = async (node, key, lat, lng, zoom, points, onGroup, onMove, preview, fitPins) => {
    const groups = JSON.parse(points);
    const { sdk, map, dispose } = await createMap(node, key, lat, lng, zoom, preview);
    if (fitPins && groups.length > 1) {
      const bounds = new sdk.LngLatBounds();
      for (const [latitude, longitude] of groups) bounds.extend([longitude, latitude]);
      map.fitBounds(bounds, {
        padding: {top: 28, right: 28, bottom: preview ? 76 : 28, left: 28},
        maxZoom: 14, duration: 0,
      });
    } else if (fitPins && preview && groups.length === 1) {
      map.panBy([0, 20], {duration: 0});
    }
    let markers = [];
    const render = () => {
      markers.forEach(marker => marker.remove());
      markers = window.passyClusters(groups, (lat,lng) => map.project([lng,lat]))
        .map(({point:[latitude, longitude, count, imageUrl], ids}) => {
      const button = document.createElement('button');
      button.type = 'button';
      if (preview) {
        button.tabIndex = -1;
        button.setAttribute('aria-hidden', 'true');
        button.style.pointerEvents = 'none';
      }
      button.textContent = count;
      button.setAttribute('aria-label', count + ' món');
      Object.assign(button.style, {
        background: '#b63f16', color: '#fff', border: '2px solid #fff',
        borderRadius: '24px', minWidth: '38px', minHeight: '38px', cursor: 'pointer',
      });
      if (imageUrl) {
        const image = document.createElement('img');
        image.alt = '';
        image.decoding = 'async';
        Object.assign(image.style, {
          width: '40px', height: '40px', objectFit: 'cover', display: 'block',
        });
        image.onload = () => {
          button.replaceChildren(image);
          Object.assign(button.style, {
            padding: '0', borderRadius: '50%',
            boxShadow: '0 2px 7px #28322d55',
          });
          image.style.borderRadius = '50%';
          if (count > 1) {
            const badge = document.createElement('span');
            badge.textContent = count;
            Object.assign(badge.style, {
              position: 'absolute', right: '-5px', top: '-5px',
              background: '#fff', color: '#39291e', padding: '2px 5px',
              borderRadius: '12px', fontWeight: '700', boxShadow: '0 1px 4px #28322d55',
            });
            button.append(badge);
          }
        };
        image.src = imageUrl;
      }
      if (!preview) button.addEventListener('click', event => {
        event.stopPropagation();
        onGroup(ids[0],ids.join(','));
      });
      return new sdk.Marker({element: button}).setLngLat([longitude, latitude]).addTo(map);
    });
    };
    render();
    if (!preview) map.on('zoomend', render);
    const reportViewport = () => {
      const center = map.getCenter();
      const bounds = map.getBounds();
      onMove(center.lat, center.lng, bounds.getSouth(), bounds.getWest(),
        bounds.getNorth(), bounds.getEast(), map.getZoom());
    };
    if (!preview) {
      map.on('moveend', reportViewport);
      reportViewport();
    }
    return () => {
      map.off('zoomend', render);
      markers.forEach(marker => marker.remove());
      dispose();
    };
  };
})();
