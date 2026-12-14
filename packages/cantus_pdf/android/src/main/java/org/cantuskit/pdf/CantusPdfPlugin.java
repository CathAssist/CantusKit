package org.cantuskit.pdf;

import android.graphics.Paint;
import android.graphics.Path;
import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMethodCodec;
import java.util.ArrayList;
import java.util.List;

public final class CantusPdfPlugin implements FlutterPlugin {
    private MethodChannel channel;

    @Override
    public void onAttachedToEngine(FlutterPluginBinding binding) {
        var messenger = binding.getBinaryMessenger();
        channel = new MethodChannel(messenger, "cantus_pdf/outlines",
                StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue());
        channel.setMethodCallHandler((call, result) -> {
            if (!call.method.equals("paths")) {
                result.notImplemented();
                return;
            }
            Paint font = new Paint(Paint.ANTI_ALIAS_FLAG);
            font.setTextSize(1000);
            List<String> paths = new ArrayList<>();
            for (Object value : (List<?>) call.arguments) {
                String text = (String) value;
                Path path = new Path();
                font.getTextPath(text, 0, text.length(), 0, 0, path);
                paths.add(font.hasGlyph(text) ? outline(path) : "");
            }
            result.success(paths);
        });
    }

    // Path.approximate is available from API 26. A contour change repeats
    // the distance fraction. Use a 0.25/1000 em tolerance before rounding.
    private static String outline(Path path) {
        if (android.os.Build.VERSION.SDK_INT < 26 || path.isEmpty()) return "";
        float[] points = path.approximate(.25f);
        StringBuilder d = new StringBuilder();
        for (int i = 0; i < points.length; i += 3) {
            boolean move = i == 0 || points[i] == points[i - 3];
            d.append(move ? 'M' : 'L').append(Math.round(points[i + 1]))
                    .append(' ').append(Math.round(-points[i + 2]));
        }
        return d.toString();
    }

    @Override
    public void onDetachedFromEngine(FlutterPluginBinding binding) {
        channel.setMethodCallHandler(null);
        channel = null;
    }
}
