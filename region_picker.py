import ctypes
import json
import sys
import tkinter as tk

try:
    ctypes.windll.shcore.SetProcessDpiAwareness(2)
except Exception:
    try:
        ctypes.windll.user32.SetProcessDPIAware()
    except Exception:
        pass


def main():
    root = tk.Tk()
    root.attributes("-fullscreen", True)
    root.attributes("-alpha", 0.28)
    root.attributes("-topmost", True)
    root.configure(bg="#090b12")
    root.config(cursor="crosshair")

    canvas = tk.Canvas(root, bg="#090b12", highlightthickness=0)
    canvas.pack(fill="both", expand=True)

    sw = root.winfo_screenwidth()
    canvas.create_text(
        sw // 2,
        54,
        text="Drag a box around your lecture video player  |  Press ESC to cancel",
        fill="#ffffff",
        font=("Segoe UI", 16, "bold"),
    )

    state = {"x0": 0, "y0": 0, "rect": None, "result": None}

    def on_down(e):
        state["x0"], state["y0"] = e.x, e.y
        if state["rect"]:
            canvas.delete(state["rect"])
        state["rect"] = canvas.create_rectangle(
            e.x, e.y, e.x, e.y, outline="#f43f5e", width=3, fill="#38bdf8", stipple="gray25"
        )

    def on_drag(e):
        if state["rect"]:
            canvas.coords(state["rect"], state["x0"], state["y0"], e.x, e.y)

    def on_up(e):
        x1, x2 = sorted([state["x0"], e.x])
        y1, y2 = sorted([state["y0"], e.y])
        w, h = x2 - x1, y2 - y1
        if w >= 120 and h >= 80:
            state["result"] = {"left": int(x1), "top": int(y1), "width": int(w), "height": int(h)}
        root.quit()

    root.bind("<Escape>", lambda e: root.quit())
    canvas.bind("<ButtonPress-1>", on_down)
    canvas.bind("<B1-Motion>", on_drag)
    canvas.bind("<ButtonRelease-1>", on_up)
    root.mainloop()
    root.destroy()

    if state["result"]:
        print(json.dumps(state["result"]))
        sys.exit(0)
    sys.exit(1)


if __name__ == "__main__":
    main()