;; Waypoint - Journey Markers and Checkpoints Smart Contract
;; A subsidiary contract to BitQuest that manages journey progression, checkpoints, and travel mechanics

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-NOT-AUTHORIZED (err u201))
(define-constant ERR-WAYPOINT-NOT-FOUND (err u202))
(define-constant ERR-WAYPOINT-ALREADY-DISCOVERED (err u203))
(define-constant ERR-INSUFFICIENT-LEVEL (err u204))
(define-constant ERR-INVALID-COORDINATES (err u205))
(define-constant ERR-WAYPOINT-INACTIVE (err u206))
(define-constant ERR-FAST-TRAVEL-BLOCKED (err u207))
(define-constant ERR-INSUFFICIENT-ENERGY (err u208))
(define-constant ERR-COOLDOWN-ACTIVE (err u209))
(define-constant ERR-INVALID-DISTANCE (err u210))
(define-constant ERR-WAYPOINT-ALREADY-EXISTS (err u211))

;; Data Variables
(define-data-var next-waypoint-id uint u1)
(define-data-var fast-travel-cost uint u10) ;; Base cost in STX
(define-data-var energy-regeneration-rate uint u1) ;; Energy per block
(define-data-var max-player-energy uint u100)

;; Waypoint data structure
(define-map waypoints
  { waypoint-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    x-coordinate: uint,
    y-coordinate: uint,
    region: (string-ascii 30),
    required-level: uint,
    discovery-reward: uint,
    is-active: bool,
    is-fast-travel-enabled: bool,
    creation-block: uint,
    creator: principal
  }
)

;; Player waypoint discoveries
(define-map player-discoveries
  { player: principal, waypoint-id: uint }
  {
    discovered: bool,
    discovery-time: uint,
    visit-count: uint
  }
)

;; Player current location and travel state
(define-map player-location
  { player: principal }
  {
    current-waypoint-id: uint,
    x-coordinate: uint,
    y-coordinate: uint,
    energy: uint,
    last-energy-update: uint,
    fast-travel-cooldown: uint
  }
)

;; Travel routes between waypoints
(define-map travel-routes
  { from-waypoint: uint, to-waypoint: uint }
  {
    distance: uint,
    energy-cost: uint,
    travel-time: uint,
    is-available: bool
  }
)

;; Journey logs for tracking player movements
(define-map journey-logs
  { player: principal, log-id: uint }
  {
    from-waypoint: uint,
    to-waypoint: uint,
    travel-method: (string-ascii 20), ;; "walk", "fast-travel", "teleport"
    timestamp: uint,
    energy-spent: uint
  }
)

;; Player journey log counters
(define-map player-log-count
  { player: principal }
  { count: uint }
)

;; Regional bonuses for discovered waypoints
(define-map regional-bonuses
  { player: principal, region: (string-ascii 30) }
  {
    waypoints-discovered: uint,
    bonus-active: bool,
    bonus-type: (string-ascii 20),
    bonus-value: uint
  }
)

;; Helper Functions

;; Calculate distance between two points using Manhattan distance
(define-private (calculate-distance (x1 uint) (y1 uint) (x2 uint) (y2 uint))
  (+ 
    (if (>= x1 x2) (- x1 x2) (- x2 x1))
    (if (>= y1 y2) (- y1 y2) (- y2 y1))
  )
)

;; Get or create player location data
(define-private (get-or-create-player-location (player principal))
  (default-to
    {
      current-waypoint-id: u0,
      x-coordinate: u0,
      y-coordinate: u0,
      energy: (var-get max-player-energy),
      last-energy-update: stacks-block-height,
      fast-travel-cooldown: u0
    }
    (map-get? player-location { player: player })
  )
)

;; Update player energy based on time passed
(define-private (update-player-energy (player principal))
  (let ((location-data (get-or-create-player-location player))
        (current-block stacks-block-height)
        (last-update (get last-energy-update location-data))
        (current-energy (get energy location-data))
        (max-energy (var-get max-player-energy))
        (regen-rate (var-get energy-regeneration-rate)))
    
    (let ((blocks-passed (if (> current-block last-update) (- current-block last-update) u0))
          (energy-to-add (* blocks-passed regen-rate))
          (calculated-energy (+ current-energy energy-to-add))
          (new-energy (if (<= calculated-energy max-energy) calculated-energy max-energy)))
      
      (map-set player-location
        { player: player }
        (merge location-data {
          energy: new-energy,
          last-energy-update: current-block
        })
      )
      new-energy
    )
  )
)

;; Check if waypoint coordinates are valid (within reasonable bounds)
(define-private (valid-coordinates (x uint) (y uint))
  (and (<= x u10000) (<= y u10000))
)

;; Public Functions

;; Initialize player location (first-time setup)
(define-public (initialize-player-location (starting-x uint) (starting-y uint))
  (let ((player tx-sender))
    (asserts! (valid-coordinates starting-x starting-y) ERR-INVALID-COORDINATES)
    
    (if (is-some (map-get? player-location { player: player }))
      (ok "Player location already initialized")
      (begin
        (map-set player-location
          { player: player }
          {
            current-waypoint-id: u0,
            x-coordinate: starting-x,
            y-coordinate: starting-y,
            energy: (var-get max-player-energy),
            last-energy-update: stacks-block-height,
            fast-travel-cooldown: u0
          }
        )
        (map-set player-log-count { player: player } { count: u0 })
        (ok "Player location initialized")
      )
    )
  )
)

;; Create a new waypoint (only contract owner)
(define-public (create-waypoint (name (string-ascii 50)) (description (string-ascii 200))
                               (x-coordinate uint) (y-coordinate uint) (region (string-ascii 30))
                               (required-level uint) (discovery-reward uint) (fast-travel-enabled bool))
  (let ((waypoint-id (var-get next-waypoint-id)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (valid-coordinates x-coordinate y-coordinate) ERR-INVALID-COORDINATES)
    (asserts! (> (len name) u0) ERR-INVALID-COORDINATES)
    
    ;; Check if waypoint already exists with this ID
    (asserts! (is-none (map-get? waypoints { waypoint-id: waypoint-id })) 
              ERR-WAYPOINT-ALREADY-EXISTS)
    
    (map-set waypoints
      { waypoint-id: waypoint-id }
      {
        name: name,
        description: description,
        x-coordinate: x-coordinate,
        y-coordinate: y-coordinate,
        region: region,
        required-level: required-level,
        discovery-reward: discovery-reward,
        is-active: true,
        is-fast-travel-enabled: fast-travel-enabled,
        creation-block: stacks-block-height,
        creator: tx-sender
      }
    )
    
    (var-set next-waypoint-id (+ waypoint-id u1))
    (ok waypoint-id)
  )
)

;; Discover a waypoint by reaching its coordinates
(define-public (discover-waypoint (waypoint-id uint))
  (let ((player tx-sender)
        (waypoint-data (unwrap! (map-get? waypoints { waypoint-id: waypoint-id }) ERR-WAYPOINT-NOT-FOUND))
        (player-location-data (get-or-create-player-location player))
        (discovery-key { player: player, waypoint-id: waypoint-id }))
    
    (asserts! (get is-active waypoint-data) ERR-WAYPOINT-INACTIVE)
    (asserts! (is-none (map-get? player-discoveries discovery-key)) ERR-WAYPOINT-ALREADY-DISCOVERED)
    
    ;; Check if player is at the waypoint coordinates (within 1 unit tolerance)
    (let ((player-x (get x-coordinate player-location-data))
          (player-y (get y-coordinate player-location-data))
          (waypoint-x (get x-coordinate waypoint-data))
          (waypoint-y (get y-coordinate waypoint-data))
          (distance (calculate-distance player-x player-y waypoint-x waypoint-y)))
      
      (asserts! (<= distance u1) ERR-INVALID-DISTANCE)
      
      ;; Record the discovery
      (map-set player-discoveries
        discovery-key
        {
          discovered: true,
          discovery-time: stacks-block-height,
          visit-count: u1
        }
      )
      
      ;; Update player's current waypoint
      (map-set player-location
        { player: player }
        (merge player-location-data {
          current-waypoint-id: waypoint-id,
          x-coordinate: waypoint-x,
          y-coordinate: waypoint-y
        })
      )
      
      ;; Update regional progress
      (let ((region (get region waypoint-data))
            (current-regional (default-to { waypoints-discovered: u0, bonus-active: false, 
                                          bonus-type: "none", bonus-value: u0 }
                                        (map-get? regional-bonuses { player: player, region: region }))))
        
        (map-set regional-bonuses
          { player: player, region: region }
          (merge current-regional {
            waypoints-discovered: (+ (get waypoints-discovered current-regional) u1)
          })
        )
      )
      
      (ok {
        waypoint-id: waypoint-id,
        reward: (get discovery-reward waypoint-data),
        region: (get region waypoint-data)
      })
    )
  )
)

;; Walk to a destination (consumes energy based on distance)
(define-public (walk-to-coordinates (target-x uint) (target-y uint))
  (let ((player tx-sender)
        (player-location-data (get-or-create-player-location player)))
    
    (asserts! (valid-coordinates target-x target-y) ERR-INVALID-COORDINATES)
    
    ;; Update energy first
    (let ((current-energy (update-player-energy player))
          (current-x (get x-coordinate player-location-data))
          (current-y (get y-coordinate player-location-data))
          (distance (calculate-distance current-x current-y target-x target-y))
          (base-energy-cost (/ distance u10))
          (energy-cost (if (> base-energy-cost u0) base-energy-cost u1))) ;; 1 energy per 10 units of distance, minimum 1
      
      (asserts! (>= current-energy energy-cost) ERR-INSUFFICIENT-ENERGY)
      
      ;; Update player location and energy
      (map-set player-location
        { player: player }
        (merge (get-or-create-player-location player) {
          x-coordinate: target-x,
          y-coordinate: target-y,
          energy: (- current-energy energy-cost),
          current-waypoint-id: u0 ;; Clear current waypoint when walking freely
        })
      )
      
      (ok {
        new-x: target-x,
        new-y: target-y,
        energy-spent: energy-cost,
        remaining-energy: (- current-energy energy-cost)
      })
    )
  )
)

;; Fast travel between discovered waypoints
(define-public (fast-travel-to-waypoint (target-waypoint-id uint))
  (let ((player tx-sender)
        (target-waypoint (unwrap! (map-get? waypoints { waypoint-id: target-waypoint-id }) ERR-WAYPOINT-NOT-FOUND))
        (player-location-data (get-or-create-player-location player))
        (discovery-key { player: player, waypoint-id: target-waypoint-id }))
    
    (asserts! (get is-active target-waypoint) ERR-WAYPOINT-INACTIVE)
    (asserts! (get is-fast-travel-enabled target-waypoint) ERR-FAST-TRAVEL-BLOCKED)
    (asserts! (is-some (map-get? player-discoveries discovery-key)) ERR-WAYPOINT-NOT-FOUND)
    (asserts! (<= (get fast-travel-cooldown player-location-data) stacks-block-height) ERR-COOLDOWN-ACTIVE)
    
    ;; Update energy and check cost
    (let ((current-energy (update-player-energy player))
          (fast-travel-energy-cost u20)) ;; Fixed cost for fast travel
      
      (asserts! (>= current-energy fast-travel-energy-cost) ERR-INSUFFICIENT-ENERGY)
      
      ;; Charge STX for fast travel
      (let ((stx-cost (var-get fast-travel-cost)))
        (unwrap! (stx-transfer? stx-cost player CONTRACT-OWNER) ERR-INSUFFICIENT-ENERGY)
        
        ;; Update player location
        (map-set player-location
          { player: player }
          (merge player-location-data {
            current-waypoint-id: target-waypoint-id,
            x-coordinate: (get x-coordinate target-waypoint),
            y-coordinate: (get y-coordinate target-waypoint),
            energy: (- current-energy fast-travel-energy-cost),
            fast-travel-cooldown: (+ stacks-block-height u10) ;; 10 block cooldown
          })
        )
        
        ;; Update visit count
        (let ((discovery-data (unwrap! (map-get? player-discoveries discovery-key) ERR-WAYPOINT-NOT-FOUND)))
          (map-set player-discoveries
            discovery-key
            (merge discovery-data {
              visit-count: (+ (get visit-count discovery-data) u1)
            })
          )
        )
        
        ;; Log the journey
        (let ((log-count (default-to u0 (get count (map-get? player-log-count { player: player })))))
          (map-set journey-logs
            { player: player, log-id: log-count }
            {
              from-waypoint: (get current-waypoint-id player-location-data),
              to-waypoint: target-waypoint-id,
              travel-method: "fast-travel",
              timestamp: stacks-block-height,
              energy-spent: fast-travel-energy-cost
            }
          )
          
          (map-set player-log-count
            { player: player }
            { count: (+ log-count u1) }
          )
        )
        
        (ok {
          waypoint-id: target-waypoint-id,
          stx-cost: stx-cost,
          energy-spent: fast-travel-energy-cost
        })
      )
    )
  )
)

;; Create travel route between waypoints (admin function)
(define-public (create-travel-route (from-waypoint uint) (to-waypoint uint) 
                                   (energy-cost uint) (travel-time uint))
  (let ((from-data (unwrap! (map-get? waypoints { waypoint-id: from-waypoint }) ERR-WAYPOINT-NOT-FOUND))
        (to-data (unwrap! (map-get? waypoints { waypoint-id: to-waypoint }) ERR-WAYPOINT-NOT-FOUND)))
    
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    
    (let ((distance (calculate-distance 
                      (get x-coordinate from-data) (get y-coordinate from-data)
                      (get x-coordinate to-data) (get y-coordinate to-data))))
      
      (map-set travel-routes
        { from-waypoint: from-waypoint, to-waypoint: to-waypoint }
        {
          distance: distance,
          energy-cost: energy-cost,
          travel-time: travel-time,
          is-available: true
        }
      )
      
      (ok true)
    )
  )
)

;; Admin Functions

;; Update fast travel cost
(define-public (set-fast-travel-cost (new-cost uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (var-set fast-travel-cost new-cost)
    (ok true)
  )
)

;; Toggle waypoint active status
(define-public (toggle-waypoint-status (waypoint-id uint))
  (let ((waypoint-data (unwrap! (map-get? waypoints { waypoint-id: waypoint-id }) ERR-WAYPOINT-NOT-FOUND)))
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    
    (map-set waypoints
      { waypoint-id: waypoint-id }
      (merge waypoint-data {
        is-active: (not (get is-active waypoint-data))
      })
    )
    
    (ok true)
  )
)

;; Read-only Functions

;; Get waypoint information
(define-read-only (get-waypoint-info (waypoint-id uint))
  (map-get? waypoints { waypoint-id: waypoint-id })
)

;; Get player location
(define-read-only (get-player-location (player principal))
  (map-get? player-location { player: player })
)

;; Check if player discovered waypoint
(define-read-only (has-discovered-waypoint (player principal) (waypoint-id uint))
  (is-some (map-get? player-discoveries { player: player, waypoint-id: waypoint-id }))
)

;; Get player's regional progress
(define-read-only (get-regional-progress (player principal) (region (string-ascii 30)))
  (map-get? regional-bonuses { player: player, region: region })
)

;; Get travel route information
(define-read-only (get-travel-route (from-waypoint uint) (to-waypoint uint))
  (map-get? travel-routes { from-waypoint: from-waypoint, to-waypoint: to-waypoint })
)

;; Get journey log entry
(define-read-only (get-journey-log (player principal) (log-id uint))
  (map-get? journey-logs { player: player, log-id: log-id })
)

;; Get player's total journey logs count
(define-read-only (get-journey-log-count (player principal))
  (default-to u0 (get count (map-get? player-log-count { player: player })))
)

;; Get next waypoint ID
(define-read-only (get-next-waypoint-id)
  (var-get next-waypoint-id)
)

;; Get current fast travel cost
(define-read-only (get-fast-travel-cost)
  (var-get fast-travel-cost)
)

;; Calculate distance between player and waypoint
(define-read-only (get-distance-to-waypoint (player principal) (waypoint-id uint))
  (let ((player-location-data (map-get? player-location { player: player }))
        (waypoint-data (map-get? waypoints { waypoint-id: waypoint-id })))
    
    (match player-location-data
      player-loc
      (match waypoint-data
        waypoint
        (some (calculate-distance 
                (get x-coordinate player-loc) (get y-coordinate player-loc)
                (get x-coordinate waypoint) (get y-coordinate waypoint)))
        none)
      none)
  )
)