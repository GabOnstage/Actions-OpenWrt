#!/bin/bash
# Runs after feeds are installed and .config is assembled, before make world.
# 25.12.6 keeps mt76 in the core tree: package/kernel/mt76 holds only the
# Makefile. The OpenWrt build fetches the source into build_dir and applies
# everything in package/kernel/mt76/patches/ there, so the patch is dropped
# into patches/ and the build applies it (and fails the job if it cannot).
set -euo pipefail

MT76="$BUILD_ROOT/package/kernel/mt76"
if [ ! -f "$MT76/Makefile" ]; then
  echo "ERROR: $MT76/Makefile not found" >&2
  exit 1
fi

PATCH_FILE="$MT76/patches/999-mt7615-ext-pa-5g-target-power.patch"
mkdir -p "$MT76/patches"
cat > "$PATCH_FILE" <<'PATCH_EOF'
--- a/mt7615/eeprom.c
+++ b/mt7615/eeprom.c
@@ -7,7 +7,8 @@
 
 #include <linux/of.h>
 #include "mt7615.h"
 #include "eeprom.h"
+#include <linux/module.h>
 
 static int mt7615_efuse_read(struct mt7615_dev *dev, u32 base,
 			     u16 addr, u8 *data)
@@ -330,6 +331,61 @@
 	}
 }
 
+/*
+ * The D-Link DIR-853 A3 keeps a placeholder in the ext-PA 5 GHz target power
+ * byte, while the per-chain 5 GHz target power table holds real calibration
+ * data. mt76 uses the placeholder whenever TSSI is disabled for 5 GHz, which
+ * pins the radio far below the hardware rating.
+ *
+ * Both the host channel limits and the power table handed to the firmware are
+ * derived from this byte, so rewrite it here, before mt7615_init_work()
+ * uploads the EEPROM, to keep the two consistent.
+ */
+static bool ext_pa_5g_fixup_enable = true;
+module_param(ext_pa_5g_fixup_enable, bool, 0644);
+MODULE_PARM_DESC(ext_pa_5g_fixup_enable,
+		 "Use the per-chain 5 GHz target power instead of the ext-PA byte");
+
+static int ext_pa_5g_raw = -1;
+module_param(ext_pa_5g_raw, int, 0644);
+MODULE_PARM_DESC(ext_pa_5g_raw,
+		 "Override the ext-PA 5 GHz target power in half-dBm units (-1: copy the per-chain table)");
+
+static void mt7615_ext_pa_5g_fixup(struct mt7615_dev *dev)
+{
+	u8 *eep = dev->mt76.eeprom.data;
+	int val;
+
+	if (!of_machine_is_compatible("dlink,dir-853-a3"))
+		return;
+
+	if (!mt7615_ext_pa_enabled(dev, NL80211_BAND_5GHZ))
+		return;
+
+	if (ext_pa_5g_raw >= 0) {
+		val = ext_pa_5g_raw;
+	} else {
+		if (!ext_pa_5g_fixup_enable)
+			return;
+
+		val = eep[MT_EE_TX0_5G_G0_TARGET_POWER];
+		if (!val)
+			return;
+	}
+
+	if (val > MT_EE_RATE_POWER_MASK)
+		val = MT_EE_RATE_POWER_MASK;
+
+	if (val == eep[MT_EE_EXT_PA_5G_TARGET_POWER])
+		return;
+
+	dev_info(dev->mt76.dev,
+		 "DIR-853 A3: ext-PA 5 GHz target power 0x%02x -> 0x%02x\n",
+		 eep[MT_EE_EXT_PA_5G_TARGET_POWER], val);
+
+	eep[MT_EE_EXT_PA_5G_TARGET_POWER] = val;
+}
+
 int mt7615_eeprom_init(struct mt7615_dev *dev, u32 addr)
 {
 	int ret;
@@ -351,6 +407,7 @@
 	memcpy(dev->mphy.macaddr, dev->mt76.eeprom.data + MT_EE_MAC_ADDR,
 	       ETH_ALEN);
 
+	mt7615_ext_pa_5g_fixup(dev);
 	return mt76_eeprom_override(&dev->mphy);
 }
 EXPORT_SYMBOL_GPL(mt7615_eeprom_init);
PATCH_EOF

# r9 so it is unambiguous in the manifest and logs
sed -i -E 's/^PKG_RELEASE:=.*/PKG_RELEASE:=9/' "$MT76/Makefile"
grep -nE '^PKG_RELEASE|^PKG_SOURCE_VERSION' "$MT76/Makefile"

# Sanity check: fetch just the one file the patch touches, from the exact
# mt76 commit the Makefile pins, and check the patch against it. There is no
# source in the package dir to patch at this point. A failure here is only a
# warning - the real gate is the post-build check of the compiled .ko.
SRC_VER="$(sed -nE 's/^PKG_SOURCE_VERSION:=(.*)/\1/p' "$MT76/Makefile" | tr -d '\r' | head -n 1)"
CHECK_DIR="$(mktemp -d)"
echo "mt76 source commit: ${SRC_VER:-unknown}"
if [ -n "$SRC_VER" ] && mkdir -p "$CHECK_DIR/mt7615" \
   && curl -fsSL --retry 3 -o "$CHECK_DIR/mt7615/eeprom.c" \
        "https://raw.githubusercontent.com/openwrt/mt76/$SRC_VER/mt7615/eeprom.c" \
   && ( cd "$CHECK_DIR" && git apply --check "$PATCH_FILE" ); then
  echo "ok: patch applies cleanly to mt76 $SRC_VER"
else
  echo "WARNING: could not confirm the patch against mt76 ${SRC_VER:-unknown} now;" >&2
  echo "         the build applies patches/ itself and fails if the patch does not apply" >&2
fi
rm -rf "$CHECK_DIR"

echo "mt76 patched: 5 GHz ext-PA target power fix"
