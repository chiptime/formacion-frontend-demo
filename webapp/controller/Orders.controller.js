sap.ui.define(
  [
    "sap/ui/core/mvc/Controller",
    "sap/ui/model/json/JSONModel",
    "../model/formatter",
    "../model/versionInfo",
  ],
  function (Controller, JSONModel, formatter, versionInfo) {
    "use strict";

    return Controller.extend("demo.pedidos.controller.Orders", {
      // Exposed so the XML view can use '.formatter.<name>'.
      formatter,

      onInit() {
        // Banner model: starts hidden and only shows if version.json is found.
        const versionModel = new JSONModel({ label: "", visible: false });
        this.getView().setModel(versionModel, "version");

        versionInfo
          .load(window.fetch.bind(window), "version.json")
          .then((info) => {
            const label = formatter.buildLabel(info);
            versionModel.setData({ label, visible: label !== "" });
          });
      },
    });
  },
);
