{{flutter_js}}
{{flutter_build_config}}

// CanvasKit lokal (bukan gstatic). CPU hanya jika WebGL tidak ada.
function _obosTanpaGpu() {
  try {
    const c = document.createElement("canvas");
    return !(c.getContext("webgl2") || c.getContext("webgl"));
  } catch (e) {
    return true;
  }
}

if ("serviceWorker" in navigator) {
  navigator.serviceWorker.getRegistrations().then((regs) => {
    regs.forEach((r) => r.unregister());
  });
}

_flutter.loader.load({
  config: {
    renderer: "canvaskit",
    canvasKitBaseUrl: "canvaskit/",
    canvasKitForceCpuOnly: _obosTanpaGpu(),
  },
});
