package org.lineageos.kukuiinstaller;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.util.AttributeSet;
import android.view.MotionEvent;
import android.view.View;

/**
 * Interactive drawing pad with crosshairs so users can immediately see whether
 * touch tracking matches physical finger movement.
 */
public class TouchTestPadView extends View {
    private final Paint gridPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint pathPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint dotPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path trail = new Path();
    private float lastX = -1f;
    private float lastY = -1f;
    private boolean touching;

    public TouchTestPadView(Context context) {
        this(context, null);
    }

    public TouchTestPadView(Context context, AttributeSet attrs) {
        this(context, attrs, 0);
    }

    public TouchTestPadView(Context context, AttributeSet attrs, int defStyleAttr) {
        super(context, attrs, defStyleAttr);
        gridPaint.setColor(0x55888888);
        gridPaint.setStrokeWidth(2f);
        gridPaint.setStyle(Paint.Style.STROKE);

        pathPaint.setColor(0xFF1976D2);
        pathPaint.setStrokeWidth(6f);
        pathPaint.setStyle(Paint.Style.STROKE);
        pathPaint.setStrokeCap(Paint.Cap.ROUND);
        pathPaint.setStrokeJoin(Paint.Join.ROUND);

        dotPaint.setColor(0xFFE53935);
        dotPaint.setStyle(Paint.Style.FILL);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        int action = event.getActionMasked();
        float x = event.getX();
        float y = event.getY();
        if (action == MotionEvent.ACTION_DOWN) {
            if (getParent() != null) {
                getParent().requestDisallowInterceptTouchEvent(true);
            }
            trail.reset();
            trail.moveTo(x, y);
            lastX = x;
            lastY = y;
            touching = true;
            invalidate();
            return true;
        } else if (action == MotionEvent.ACTION_MOVE) {
            trail.lineTo(x, y);
            lastX = x;
            lastY = y;
            touching = true;
            invalidate();
            return true;
        } else if (action == MotionEvent.ACTION_UP || action == MotionEvent.ACTION_CANCEL) {
            lastX = x;
            lastY = y;
            touching = false;
            if (getParent() != null) {
                getParent().requestDisallowInterceptTouchEvent(false);
            }
            invalidate();
            return true;
        }
        return super.onTouchEvent(event);
    }

    @Override
    protected void onDraw(Canvas canvas) {
        super.onDraw(canvas);
        float w = getWidth();
        float h = getHeight();
        canvas.drawRect(2f, 2f, w - 2f, h - 2f, gridPaint);
        canvas.drawLine(w / 2f, 0f, w / 2f, h, gridPaint);
        canvas.drawLine(0f, h / 2f, w, h / 2f, gridPaint);
        float r = 14f;
        float pad = 28f;
        canvas.drawCircle(pad, pad, r, gridPaint);
        canvas.drawCircle(w - pad, pad, r, gridPaint);
        canvas.drawCircle(pad, h - pad, r, gridPaint);
        canvas.drawCircle(w - pad, h - pad, r, gridPaint);

        canvas.drawPath(trail, pathPaint);
        if (lastX >= 0f && lastY >= 0f) {
            canvas.drawCircle(lastX, lastY, touching ? 22f : 14f, dotPaint);
        }
    }
}
