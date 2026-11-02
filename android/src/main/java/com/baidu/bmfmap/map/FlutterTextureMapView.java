package com.baidu.bmfmap.map;

import com.baidu.bmfmap.BMFMapController;
import com.baidu.bmfmap.LifecycleProxy;
import com.baidu.bmfmap.utils.Env;
import com.baidu.mapapi.map.TextureMapView;

import android.content.Context;
import android.util.Log;
import android.view.View;
import android.view.ViewParent;
import androidx.annotation.NonNull;
import androidx.lifecycle.DefaultLifecycleObserver;
import androidx.lifecycle.Lifecycle;
import androidx.lifecycle.LifecycleOwner;
import io.flutter.plugin.platform.PlatformView;

public class FlutterTextureMapView implements PlatformView, DefaultLifecycleObserver {
    
    private static final String TAG = "FlutterMapView";

    private TextureMapView mTextureMapView;

    private Context mContext;

    private BMFMapController mMapController;

    private LifecycleProxy mLifecycleProxy;
    
    
    private boolean mIsDisposed;

    private final Runnable mRedrawAfterResume = new Runnable() {
        @Override
        public void run() {
            if (mIsDisposed || mTextureMapView == null) {
                return;
            }
            // Flutter restores its outer texture after dispatching ON_RESUME.
            // Request a new SDK frame and repaint the outer texture on the next
            // frame, even when the map is idle and no touch requests a redraw.
            mTextureMapView.getMap().mapRefresh(0);
            mTextureMapView.invalidate();
            ViewParent parent = mTextureMapView.getParent();
            if (parent instanceof View) {
                ((View) parent).invalidate();
            }
        }
    };

    public FlutterTextureMapView(Context context, BMFMapController bmfMapController,
                                 LifecycleProxy lifecycleProxy) {
        this.mContext = context;
        this.mMapController = bmfMapController;
        mTextureMapView = mMapController.getFlutterMapViewWrapper().getTextureMapView();
        this.mLifecycleProxy = lifecycleProxy;
        Lifecycle lifecycle = mLifecycleProxy.getLifecycle();
        if (lifecycle != null) {
            lifecycle.addObserver(this);
        }
    }

    @Override
    public View getView() {
        if (Env.DEBUG) {
            Log.d(TAG, "getView");
        }

        return mTextureMapView;
    }

    @Override
    public void dispose() {
        if (Env.DEBUG) {
            Log.d(TAG, "dispose");
        }
        
        if (mIsDisposed) {
            return;
        }
        mIsDisposed = true;
        if (mTextureMapView != null) {
            mTextureMapView.removeCallbacks(mRedrawAfterResume);
        }
        
        if (mMapController != null) {
            mMapController.release();
        }

        Lifecycle lifecycle = mLifecycleProxy.getLifecycle();
        if (lifecycle != null) {
            lifecycle.removeObserver(this);
        }

        if (null != mTextureMapView) {
            mTextureMapView.onDestroy();
            mTextureMapView = null;
        }
    }

    @Override
    public void onCreate(@NonNull LifecycleOwner owner) {
        
    }

    @Override
    public void onStart(@NonNull LifecycleOwner owner) {
        
    }

    @Override
    public void onResume(@NonNull LifecycleOwner owner) {
        if (!mIsDisposed && null != mTextureMapView) {
            mTextureMapView.onResume();
            mTextureMapView.removeCallbacks(mRedrawAfterResume);
            mTextureMapView.postOnAnimation(mRedrawAfterResume);
        }
    }

    @Override
    public void onPause(@NonNull LifecycleOwner owner) {
        if (!mIsDisposed && null != mTextureMapView) {
            mTextureMapView.removeCallbacks(mRedrawAfterResume);
            mTextureMapView.onPause();
        }
    }

    @Override
    public void onStop(@NonNull LifecycleOwner owner) {
        
    }

    @Override
    public void onDestroy(@NonNull LifecycleOwner owner) {
        owner.getLifecycle().removeObserver(this);
        if (!mIsDisposed && null != mTextureMapView) {
            mTextureMapView.removeCallbacks(mRedrawAfterResume);
            mTextureMapView.onDestroy();
            mTextureMapView = null;
        }
    }
    
}
