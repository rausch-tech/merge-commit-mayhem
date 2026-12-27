// Frontend tests, run under happy-dom so canvas/document/window are
// available without a real browser.
export default {
  test: {
    environment: "happy-dom",
    include: ["tests-frontend/**/*.test.js"],
    globals: false,
    reporters: ["default"],
  },
};
