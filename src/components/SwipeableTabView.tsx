import { animate, motion, useMotionValue } from "framer-motion";
import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type PointerEvent as ReactPointerEvent,
  type ReactNode,
} from "react";

import { hapticSelection } from "@/native/haptics";

const EDGE_GUARD_PX = 28;
const LOCK_THRESHOLD_PX = 10;
const FAST_FLICK_MIN_PX = 24;
const FAST_FLICK_VELOCITY_PX_PER_MS = 0.35;
const RUBBER_BAND_FACTOR = 0.22;

const PAGER_SPRING = {
  type: "spring" as const,
  stiffness: 380,
  damping: 36,
  mass: 0.85,
};

export interface SwipeableTabPanel<T extends string> {
  id: T;
  content: ReactNode;
}

export interface SwipeableTabViewProps<T extends string> {
  panels: readonly SwipeableTabPanel<T>[];
  active: T;
  onChange: (next: T) => void;
}

function hasHorizontalScrollableAncestor(
  target: HTMLElement | null,
  boundary: HTMLElement | null,
): boolean {
  let node = target;
  while (node && node !== boundary) {
    const style = window.getComputedStyle(node);
    const overflowX = style.overflowX;
    if (
      (overflowX === "auto" || overflowX === "scroll") &&
      node.scrollWidth > node.clientWidth + 2
    ) {
      return true;
    }
    node = node.parentElement;
  }
  return false;
}

/**
 * Native-feeling side-by-side horizontal tab pager (e.g. وعده غذایی ↔ برنامه غذایی,
 * برنامه تمرینی ↔ فعالیت).
 *
 * - Keeps sibling tabs mounted side-by-side inside a clipped `overflow-x-hidden`
 *   viewport so swiping follows the finger 1:1 on the GPU via `useMotionValue`
 *   (zero React re-renders per pixel, zero `AnimatePresence mode="wait"` lag,
 *   and zero horizontal scroll bleed onto the header / PillTabBar).
 * - Leaves 28px strips on both edges untouched so SideMenu (right edge) and
 *   SwipeBackGesture (left edge) continue working cleanly.
 * - Collapses inactive tab height when settled so tall inactive tabs never add
 *   dead scroll space below short active tabs.
 */
export default function SwipeableTabView<T extends string>({
  panels,
  active,
  onChange,
}: SwipeableTabViewProps<T>) {
  const isRtl =
    typeof document !== "undefined" ? document.documentElement.dir !== "ltr" : true;

  // Visual left-to-right order matches PillTabBar: in RTL, index 0 sits on the
  // right and index 1 sits on the left so pulling finger right (+dx) smoothly
  // reveals the left tab, and pulling left (-dx) reveals the right tab.
  const visualPanels = isRtl ? [...panels].reverse() : [...panels];
  const activeIndex = Math.max(
    0,
    panels.findIndex((p) => p.id === active),
  );
  const visualIndex = isRtl ? panels.length - 1 - activeIndex : activeIndex;

  const containerRef = useRef<HTMLDivElement>(null);
  const widthRef = useRef(0);
  const trackX = useMotionValue(0);
  const animRef = useRef<ReturnType<typeof animate> | null>(null);
  const committedBySwipeRef = useRef<T | null>(null);
  const suppressClickRef = useRef(false);
  const visualIndexRef = useRef(visualIndex);
  visualIndexRef.current = visualIndex;

  const [transitioning, setTransitioning] = useState(false);

  const gestureRef = useRef<{
    pointerId: number;
    startX: number;
    startY: number;
    lastX: number;
    lastTime: number;
    velocityX: number;
    baseX: number;
    width: number;
    locked: "horizontal" | "vertical" | null;
  } | null>(null);

  useLayoutEffect(() => {
    function measure() {
      const w = containerRef.current?.getBoundingClientRect().width ?? 0;
      if (w <= 0) return;
      widthRef.current = w;
      if (!gestureRef.current?.locked) {
        animRef.current?.stop();
        trackX.set(-visualIndexRef.current * w);
      }
    }

    measure();
    const observer = new ResizeObserver(measure);
    if (containerRef.current) observer.observe(containerRef.current);
    return () => observer.disconnect();
  }, [trackX]);

  // Animate cleanly when `active` changes via PillTabBar tap (skip if we
  // already kicked off a momentum spring from a completed swipe).
  useEffect(() => {
    if (committedBySwipeRef.current === active) {
      committedBySwipeRef.current = null;
      return;
    }

    const w = widthRef.current || containerRef.current?.getBoundingClientRect().width || 0;
    if (w <= 0) return;
    widthRef.current = w;

    const targetX = -visualIndex * w;
    if (Math.abs(trackX.get() - targetX) < 0.5) {
      trackX.set(targetX);
      setTransitioning(false);
      return;
    }

    setTransitioning(true);
    animRef.current?.stop();
    animRef.current = animate(trackX, targetX, {
      ...PAGER_SPRING,
      onComplete: () => {
        setTransitioning(false);
      },
    });
  }, [active, visualIndex, trackX]);

  useEffect(() => {
    return () => {
      animRef.current?.stop();
    };
  }, []);

  function handlePointerDown(e: ReactPointerEvent<HTMLDivElement>) {
    if (e.button !== 0 && e.pointerType === "mouse") return;
    if (panels.length < 2) return;

    const viewportW = window.innerWidth;
    if (e.clientX <= EDGE_GUARD_PX || e.clientX >= viewportW - EDGE_GUARD_PX) {
      return;
    }

    const target = e.target as HTMLElement | null;
    if (
      target?.closest(
        'input, textarea, select, [contenteditable="true"], [data-no-tab-swipe="true"]',
      )
    ) {
      return;
    }

    if (hasHorizontalScrollableAncestor(target, containerRef.current)) {
      return;
    }

    const w = widthRef.current || containerRef.current?.getBoundingClientRect().width || 0;
    if (w <= 0) return;
    widthRef.current = w;

    gestureRef.current = {
      pointerId: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      lastX: e.clientX,
      lastTime: performance.now(),
      velocityX: 0,
      baseX: -visualIndex * w,
      width: w,
      locked: null,
    };
  }

  function handlePointerMove(e: ReactPointerEvent<HTMLDivElement>) {
    const state = gestureRef.current;
    if (!state || state.pointerId !== e.pointerId) return;

    const dx = e.clientX - state.startX;
    const dy = e.clientY - state.startY;

    if (state.locked === null) {
      if (Math.abs(dx) < LOCK_THRESHOLD_PX && Math.abs(dy) < LOCK_THRESHOLD_PX) {
        return;
      }
      if (Math.abs(dx) > Math.abs(dy) * 1.25) {
        state.locked = "horizontal";
        animRef.current?.stop();
        // Capture current visual offset in case a previous spring was still settling.
        state.baseX = trackX.get();
        state.startX = e.clientX;
        state.lastX = e.clientX;
        state.lastTime = performance.now();
        setTransitioning(true);
        try {
          e.currentTarget.setPointerCapture(e.pointerId);
        } catch {
          // Ignore if capture is unavailable.
        }
      } else {
        state.locked = "vertical";
        return;
      }
    }

    if (state.locked !== "horizontal") return;

    const now = performance.now();
    const dt = now - state.lastTime;
    if (dt > 0) {
      const instantVx = (e.clientX - state.lastX) / dt;
      state.velocityX = state.velocityX * 0.4 + instantVx * 0.6;
      state.lastX = e.clientX;
      state.lastTime = now;
    }

    const delta = e.clientX - state.startX;
    const rawX = state.baseX + delta;
    const maxX = 0;
    const minX = -(panels.length - 1) * state.width;

    let nextX = rawX;
    if (rawX > maxX) {
      nextX = maxX + (rawX - maxX) * RUBBER_BAND_FACTOR;
    } else if (rawX < minX) {
      nextX = minX + (rawX - minX) * RUBBER_BAND_FACTOR;
    }

    trackX.set(nextX);
  }

  function finishGesture(e: ReactPointerEvent<HTMLDivElement>, cancelled: boolean) {
    const state = gestureRef.current;
    if (!state || state.pointerId !== e.pointerId) return;
    gestureRef.current = null;

    if (state.locked !== "horizontal") return;

    suppressClickRef.current = true;
    window.setTimeout(() => {
      suppressClickRef.current = false;
    }, 80);

    const dx = e.clientX - state.startX;
    const absDx = Math.abs(dx);
    const absVx = Math.abs(state.velocityX);
    const distanceThreshold = Math.min(72, state.width * 0.24);
    const isFlick =
      absDx >= FAST_FLICK_MIN_PX &&
      absVx >= FAST_FLICK_VELOCITY_PX_PER_MS &&
      Math.sign(dx) === Math.sign(state.velocityX);
    const shouldSwitch = !cancelled && (absDx >= distanceThreshold || isFlick);

    let nextLogicalIndex = activeIndex;
    if (shouldSwitch && dx !== 0) {
      const stepDelta = isRtl ? (dx > 0 ? 1 : -1) : dx < 0 ? 1 : -1;
      const candidate = activeIndex + stepDelta;
      if (candidate >= 0 && candidate < panels.length) {
        nextLogicalIndex = candidate;
      }
    }

    const nextVisualIndex = isRtl
      ? panels.length - 1 - nextLogicalIndex
      : nextLogicalIndex;
    const targetX = -nextVisualIndex * state.width;

    animRef.current?.stop();
    animRef.current = animate(trackX, targetX, {
      ...PAGER_SPRING,
      velocity: state.velocityX * 1000,
      onComplete: () => {
        setTransitioning(false);
      },
    });

    if (nextLogicalIndex !== activeIndex) {
      const nextId = panels[nextLogicalIndex].id;
      committedBySwipeRef.current = nextId;
      hapticSelection();
      onChange(nextId);
    }
  }

  return (
    <div
      ref={containerRef}
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={(e) => finishGesture(e, false)}
      onPointerCancel={(e) => finishGesture(e, true)}
      onClickCapture={(e) => {
        if (suppressClickRef.current) {
          e.preventDefault();
          e.stopPropagation();
          suppressClickRef.current = false;
        }
      }}
      className="w-full overflow-x-hidden touch-pan-y"
    >
      <motion.div
        dir="ltr"
        style={{ x: trackX }}
        className="flex w-full items-start will-change-transform"
      >
        {visualPanels.map((panel) => {
          const isActivePanel = panel.id === active;
          const collapseInactive = !isActivePanel && !transitioning;

          return (
            <div
              key={panel.id}
              dir={isRtl ? "rtl" : "ltr"}
              aria-hidden={!isActivePanel}
              className={`w-full shrink-0 ${
                collapseInactive ? "pointer-events-none h-0 overflow-hidden" : "min-h-[65vh]"
              }`}
            >
              {panel.content}
            </div>
          );
        })}
      </motion.div>
    </div>
  );
}
