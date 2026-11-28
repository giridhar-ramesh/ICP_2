//------------------------------------------------------------------------------
// g9_types: constants and types shared by the whole testbench
//------------------------------------------------------------------------------
localparam int IMG_W         = 28;
localparam int IMG_PIXELS    = 784;
localparam int NUM_CLASSES   = 10;
localparam int CLK_PERIOD_NS = 10;

// One image, row-major, pixel 0 = top-left = first pixel sent
typedef bit [7:0]   image_t  [IMG_PIXELS];
// Ten int8 class scores, class 0 first
typedef byte signed scores_t [NUM_CLASSES];

// Image types from V-plan v2. IMG_REAL means the pixels are filled in
// from a file (MNIST) instead of being generated.
typedef enum {
    IMG_REAL,
    IMG_RANDOM,
    IMG_SPARSE,
    IMG_ZERO,
    IMG_FULL,
    IMG_IMPULSE,
    IMG_STRIPES,
    IMG_CHECKER
} img_type_e;

// Ready patterns for fc_out_ready
typedef enum {
    READY_ALWAYS,   // high the whole time
    READY_RANDOM,   // each cycle low with chance low_pct
    READY_LOW       // held low the whole time
} ready_mode_e;

// Index of the highest score (first one wins on a tie)
function automatic int unsigned argmax(scores_t s);
    int unsigned w = 0;
    for (int c = 1; c < NUM_CLASSES; c++) if (s[c] > s[w]) w = c;
    return w;
endfunction

function automatic string scores2string(scores_t s);
    string r = "";
    foreach (s[c]) r = {r, $sformatf("%0d ", s[c])};
    return r;
endfunction
