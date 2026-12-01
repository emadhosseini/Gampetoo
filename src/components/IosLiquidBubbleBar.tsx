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

export interface LiquidBubbleTabItem<T extends string> {
  id: T;
  renderContent: (state: { isActive: boolean; isHovered: boolean }) => ReactNode;
  ariaLabel?: string;
}

export interface IosLiquidBubbleBarProps<T extends string> {
  items: LiquidBubbleTabItem<T>[];
  activeId: T;
  onSelect: (id: T) => void;
  ariaLabel?: string;
  heightClass?: string;
  className?: string;
}

interface SlotRect {
  left: number;
  width: number;
}

const DRAG_THRESHOLD_PX = 6;
const LENS_SPRING = { type: "spring" as const, stiffness: 420, damping: 32, mass: 0.8 };

/**
 * Apple iOS interactive dark Liquid Glass dock / segmented pill bar.
 *
 * - Tap any item: the translucent glass lens glides into place with a crisp
 *   spring.
 * - Press & drag across the bar: the lens tracks the thumb at 120fps via
 *   motion values (zero React re-renders per pixel) with haptic ticks on each
 *   tab boundary, snapping cleanly to the hovered tab on release.
 */
export default function IosLiquidBubbleBar<T extends string>({
  items,
  activeId,
  onSelect,
  ariaLabel,
  heightClass = "h-[62px]",
  className = "",
}: IosLiquidBubbleBarProps<T>) {
  const navRef = useRef<HTMLElement>(null);
  const itemRefs = useRef<Record<string, HTMLButtonElement | null>>({});
  const slotsRef = useRef<Record<string, SlotRect>>({});

  const [measured, setMeasured] = useState(false);
  const [dragging, setDragging] = useState(false);
  const [hoveredId, setHoveredId] = useState<T | null>(null);

  const bubbleX = useMotionValue(0);
  const bubbleW = useMotionValue(0);
  const hasSnappedInitialRef = useRef(false);
  const justDraggedRef = useRef(false);

  const dragStateRef = useRef<{
    pointerId: number;
    startX: number;
    isDragging: boolean;
    lastHoveredId: T | null;
    navLeft: number;
    navWidth: number;
  } | null>(null);

  // Stable key so inline `items.map(...)` arrays from callers never retrigger
  // ResizeObserver teardown / synchronous layout reflow on every render.
  const itemIdsKey = items.map((item) => item.id).join("|");
  const activeIdRef = useRef(activeId);
  activeIdRef.current = activeId;

  useLayoutEffect(() => {
    function measure() {
      const nav = navRef.current;
      if (!nav) return;
      const navRect = nav.getBoundingClientRect();
      if (navRect.width <= 0) return;

      const next: Record<string, SlotRect> = {};
      for (const id of itemIdsKey.split("|")) {
        const el = itemRefs.current[id];
        if (!el) continue;
        const rect = el.getBoundingClientRect();
        next[id] = {
          left: rect.left - navRect.left,
          width: rect.width,
        };
      }

      slotsRef.current = next;
      const slot = next[activeIdRef.current];
      if (slot && !dragStateRef.current?.isDragging) {
        bubbleX.set(slot.left + 2);
        bubbleW.set(Math.max(0, slot.width - 4));
        hasSnappedInitialRef.current = true;
      }
      setMeasured(Boolean(slot && slot.width > 0));
    }

    measure();
    const observer = new ResizeObserver(measure);
    if (navRef.current) observer.observe(navRef.current);
    return () => observer.disconnect();
  }, [itemIdsKey, bubbleX, bubbleW]);

  useEffect(() => {
    if (dragging) return;
    const slot = slotsRef.current[activeId];
    if (!slot || slot.width <= 0) return;

    const targetX = slot.left + 2;
    const targetW = Math.max(0, slot.width - 4);

    if (!hasSnappedInitialRef.current) {
      bubbleX.set(targetX);
      bubbleW.set(targetW);
      hasSnappedInitialRef.current = true;
      setMeasured(true);
      return;
    }

    const animX = animate(bubbleX, targetX, LENS_SPRING);
    const animW = animate(bubbleW, targetW, LENS_SPRING);
    return () => {
      animX.stop();
      animW.stop();
    };
  }, [activeId, dragging, bubbleX, bubbleW]);

  function findItemAtX(localX: number): T {
    let bestId = activeId;
    let bestDist = Infinity;

    for (const item of items) {
      const slot = slotsRef.current[item.id];
      if (!slot) continue;
      if (localX >= slot.left && localX <= slot.left + slot.width) {
        return item.id;
      }
      const center = slot.left + slot.width / 2;
      const dist = Math.abs(localX - center);
      if (dist < bestDist) {
        bestDist = dist;
        bestId = item.id;
      }
    }

    return bestId;
  }

  function handlePointerDown(e: ReactPointerEvent<HTMLElement>) {
    if (e.button !== 0 && e.pointerType === "mouse") return;
    const navRect = navRef.current?.getBoundingClientRect();
    if (!navRect) return;

    dragStateRef.current = {
      pointerId: e.pointerId,
      startX: e.clientX,
      isDragging: false,
      lastHoveredId: activeId,
      navLeft: navRect.left,
      navWidth: navRect.width,
    };
  }

  function handlePointerMove(e: ReactPointerEvent<HTMLElement>) {
    const state = dragStateRef.current;
    if (!state || state.pointerId !== e.pointerId) return;

    const dx = e.clientX - state.startX;
    if (!state.isDragging) {
      if (Math.abs(dx) < DRAG_THRESHOLD_PX) return;
      state.isDragging = true;
      setDragging(true);
      try {
        e.currentTarget.setPointerCapture(e.pointerId);
      } catch {
        // Ignore if capture is unavailable.
      }
    }

    const localX = e.clientX - state.navLeft;
    const hitId = findItemAtX(localX);
    const activeSlot = slotsRef.current[hitId] ?? slotsRef.current[activeId];
    const targetW = Math.max(0, (activeSlot?.width ?? 64) - 4);
    const halfW = targetW / 2;
    const clampedLeft = Math.max(
      4,
      Math.min(state.navWidth - targetW - 4, localX - halfW),
    );

    bubbleX.set(clampedLeft);
    bubbleW.set(targetW);

    if (hitId !== state.lastHoveredId) {
      state.lastHoveredId = hitId;
      setHoveredId(hitId);
      hapticSelection();
    }
  }

  function finishDrag(e: ReactPointerEvent<HTMLElement>, cancelled: boolean) {
    const state = dragStateRef.current;
    if (!state || state.pointerId !== e.pointerId) return;
    dragStateRef.current = null;

    if (!state.isDragging) return;

    justDraggedRef.current = true;
    window.setTimeout(() => {
      justDraggedRef.current = false;
    }, 60);

    const targetId = !cancelled ? state.lastHoveredId : null;
    setDragging(false);
    setHoveredId(null);

    if (targetId && targetId !== activeId) {
      onSelect(targetId);
    } else {
      const slot = slotsRef.current[activeId];
      if (slot) {
        animate(bubbleX, slot.left + 2, LENS_SPRING);
        animate(bubbleW, Math.max(0, slot.width - 4), LENS_SPRING);
      }
    }
  }

  return (
    <nav
      ref={navRef}
      aria-label={ariaLabel}
      data-no-tab-swipe="true"
      onPointerDown={handlePointerDown}
      onPointerMove={handlePointerMove}
      onPointerUp={(e) => finishDrag(e, false)}
      onPointerCancel={(e) => finishDrag(e, true)}
      className={`ios-glass-dock relative flex ${heightClass} touch-none items-center justify-between overflow-hidden rounded-full p-1 select-none ${className}`}
    >
      {/* Clean Refractive Glass Active Lens */}
      {measured && (
        <motion.div
          aria-hidden="true"
          style={{ x: bubbleX, width: bubbleW }}
          animate={{ scale: dragging ? 1.02 : 1 }}
          transition={{ type: "spring", stiffness: 460, damping: 30 }}
          className={`pointer-events-none absolute inset-y-1 left-0 z-0 rounded-full transition-[background-color,box-shadow] duration-150 ${
            dragging ? "ios-glass-lens-dragging" : "ios-glass-lens"
          }`}
        />
      )}

      {items.map((item) => {
        const isActive = item.id === activeId;
        const isHovered = dragging && item.id === hoveredId;
        const highlighted = dragging ? isHovered : isActive;

        return (
          <button
            key={item.id}
            ref={(el) => {
              itemRefs.current[item.id] = el;
            }}
            type="button"
            aria-label={item.ariaLabel}
            aria-current={isActive ? "page" : undefined}
            onClick={() => {
              if (dragging || justDraggedRef.current) return;
              hapticSelection();
              if (item.id !== activeId) {
                onSelect(item.id);
              }
            }}
            className="relative z-10 flex h-full flex-1 items-center justify-center [-webkit-tap-highlight-color:transparent]"
          >
            <motion.span
              animate={highlighted ? { scale: 1.04 } : { scale: 1 }}
              whileTap={{ scale: 0.94 }}
              transition={{ type: "spring", stiffness: 460, damping: 26 }}
              className="flex items-center justify-center"
            >
              {item.renderContent({ isActive: highlighted, isHovered })}
            </motion.span>
          </button>
        );
      })}
    </nav>
  );
}
