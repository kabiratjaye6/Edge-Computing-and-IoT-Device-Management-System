;; Edge Computing and IoT Device Management System
;; Device Manager Contract - Core device registration and lifecycle management

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-DEVICE-NOT-FOUND (err u101))
(define-constant ERR-DEVICE-ALREADY-EXISTS (err u102))
(define-constant ERR-INVALID-STATUS (err u103))
(define-constant ERR-INVALID-DEVICE-TYPE (err u104))
(define-constant ERR-INVALID-LOCATION (err u105))
(define-constant ERR-DEVICE-OFFLINE (err u106))
(define-constant ERR-MAINTENANCE-REQUIRED (err u107))

;; Data Variables
(define-data-var next-device-id uint u1)
(define-data-var total-devices uint u0)
(define-data-var active-devices uint u0)

;; Device status constants
(define-constant STATUS-ACTIVE "active")
(define-constant STATUS-MAINTENANCE "maintenance")
(define-constant STATUS-OFFLINE "offline")
(define-constant STATUS-RETIRED "retired")

;; Device type constants
(define-constant TYPE-SENSOR "sensor")
(define-constant TYPE-GATEWAY "gateway")
(define-constant TYPE-EDGE-SERVER "edge-server")
(define-constant TYPE-MOBILE "mobile")

;; Data Maps
(define-map devices
  { device-id: uint }
  {
    owner: principal,
    device-name: (string-ascii 50),
    device-type: (string-ascii 20),
    capabilities: (list 10 (string-ascii 30)),
    location-lat: int,
    location-lon: int,
    status: (string-ascii 20),
    last-heartbeat: uint,
    performance-score: uint,
    registration-block: uint,
    total-uptime: uint,
    maintenance-count: uint
  }
)

(define-map device-owners
  { owner: principal }
  { device-ids: (list 50 uint) }
)

(define-map device-capabilities
  { device-id: uint }
  {
    cpu-cores: uint,
    memory-mb: uint,
    storage-gb: uint,
    network-speed: uint,
    power-consumption: uint
  }
)

(define-map device-metrics
  { device-id: uint }
  {
    cpu-usage: uint,
    memory-usage: uint,
    storage-usage: uint,
    temperature: uint,
    battery-level: uint,
    last-updated: uint
  }
)

;; Private Functions

(define-private (is-valid-device-type (device-type (string-ascii 20)))
  (or
    (is-eq device-type TYPE-SENSOR)
    (or
      (is-eq device-type TYPE-GATEWAY)
      (or
        (is-eq device-type TYPE-EDGE-SERVER)
        (is-eq device-type TYPE-MOBILE)
      )
    )
  )
)

(define-private (is-valid-status (status (string-ascii 20)))
  (or
    (is-eq status STATUS-ACTIVE)
    (or
      (is-eq status STATUS-MAINTENANCE)
      (or
        (is-eq status STATUS-OFFLINE)
        (is-eq status STATUS-RETIRED)
      )
    )
  )
)

(define-private (is-valid-location (lat int) (lon int))
  (and
    (and (>= lat -90000000) (<= lat 90000000))
    (and (>= lon -180000000) (<= lon 180000000))
  )
)

(define-private (update-device-count (old-status (string-ascii 20)) (new-status (string-ascii 20)))
  (begin
    (if (is-eq old-status STATUS-ACTIVE)
      (var-set active-devices (- (var-get active-devices) u1))
      true
    )
    (if (is-eq new-status STATUS-ACTIVE)
      (var-set active-devices (+ (var-get active-devices) u1))
      true
    )
  )
)

;; Public Functions

;; Register a new device
(define-public (register-device
  (device-name (string-ascii 50))
  (device-type (string-ascii 20))
  (capabilities (list 10 (string-ascii 30)))
  (location-lat int)
  (location-lon int)
  (cpu-cores uint)
  (memory-mb uint)
  (storage-gb uint)
  (network-speed uint)
  (power-consumption uint)
)
  (let
    (
      (device-id (var-get next-device-id))
      (current-block block-height)
    )
    (asserts! (is-valid-device-type device-type) ERR-INVALID-DEVICE-TYPE)
    (asserts! (is-valid-location location-lat location-lon) ERR-INVALID-LOCATION)
    (asserts! (> cpu-cores u0) ERR-INVALID-DEVICE-TYPE)
    (asserts! (> memory-mb u0) ERR-INVALID-DEVICE-TYPE)
    (asserts! (> storage-gb u0) ERR-INVALID-DEVICE-TYPE)

    ;; Store device information
    (map-set devices
      { device-id: device-id }
      {
        owner: tx-sender,
        device-name: device-name,
        device-type: device-type,
        capabilities: capabilities,
        location-lat: location-lat,
        location-lon: location-lon,
        status: STATUS-ACTIVE,
        last-heartbeat: current-block,
        performance-score: u100,
        registration-block: current-block,
        total-uptime: u0,
        maintenance-count: u0
      }
    )

    ;; Store device capabilities
    (map-set device-capabilities
      { device-id: device-id }
      {
        cpu-cores: cpu-cores,
        memory-mb: memory-mb,
        storage-gb: storage-gb,
        network-speed: network-speed,
        power-consumption: power-consumption
      }
    )

    ;; Initialize device metrics
    (map-set device-metrics
      { device-id: device-id }
      {
        cpu-usage: u0,
        memory-usage: u0,
        storage-usage: u0,
        temperature: u25,
        battery-level: u100,
        last-updated: current-block
      }
    )

    ;; Update owner's device list
    (let
      (
        (current-devices (default-to { device-ids: (list) } (map-get? device-owners { owner: tx-sender })))
        (updated-devices (unwrap-panic (as-max-len? (append (get device-ids current-devices) device-id) u50)))
      )
      (map-set device-owners
        { owner: tx-sender }
        { device-ids: updated-devices }
      )
    )

    ;; Update counters
    (var-set next-device-id (+ device-id u1))
    (var-set total-devices (+ (var-get total-devices) u1))
    (var-set active-devices (+ (var-get active-devices) u1))

    (ok device-id)
  )
)

;; Update device status
(define-public (update-device-status (device-id uint) (new-status (string-ascii 20)))
  (let
    (
      (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
    )
    (asserts! (is-eq (get owner device-data) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-status new-status) ERR-INVALID-STATUS)

    ;; Update device count tracking
    (update-device-count (get status device-data) new-status)

    ;; Update maintenance count if entering maintenance
    (let
      (
        (maintenance-count
          (if (is-eq new-status STATUS-MAINTENANCE)
            (+ (get maintenance-count device-data) u1)
            (get maintenance-count device-data)
          )
        )
      )
      (map-set devices
        { device-id: device-id }
        (merge device-data {
          status: new-status,
          maintenance-count: maintenance-count
        })
      )
    )

    (ok true)
  )
)

;; Send heartbeat to update device status
(define-public (send-heartbeat (device-id uint))
  (let
    (
      (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
      (current-block block-height)
    )
    (asserts! (is-eq (get owner device-data) tx-sender) ERR-NOT-AUTHORIZED)

    ;; Calculate uptime since last heartbeat
    (let
      (
        (uptime-increase (- current-block (get last-heartbeat device-data)))
        (new-uptime (+ (get total-uptime device-data) uptime-increase))
      )
      (map-set devices
        { device-id: device-id }
        (merge device-data {
          last-heartbeat: current-block,
          total-uptime: new-uptime,
          status: (if (is-eq (get status device-data) STATUS-OFFLINE) STATUS-ACTIVE (get status device-data))
        })
      )
    )

    (ok true)
  )
)

;; Update device metrics
(define-public (update-device-metrics
  (device-id uint)
  (cpu-usage uint)
  (memory-usage uint)
  (storage-usage uint)
  (temperature uint)
  (battery-level uint)
)
  (let
    (
      (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
    )
    (asserts! (is-eq (get owner device-data) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= cpu-usage u100) ERR-INVALID-STATUS)
    (asserts! (<= memory-usage u100) ERR-INVALID-STATUS)
    (asserts! (<= storage-usage u100) ERR-INVALID-STATUS)
    (asserts! (<= battery-level u100) ERR-INVALID-STATUS)

    (map-set device-metrics
      { device-id: device-id }
      {
        cpu-usage: cpu-usage,
        memory-usage: memory-usage,
        storage-usage: storage-usage,
        temperature: temperature,
        battery-level: battery-level,
        last-updated: block-height
      }
    )

    ;; Update performance score based on metrics
    (let
      (
        (performance-score
          (/ (+ (- u100 cpu-usage) (- u100 memory-usage) (- u100 storage-usage) battery-level) u4)
        )
      )
      (map-set devices
        { device-id: device-id }
        (merge device-data { performance-score: performance-score })
      )
    )

    (ok true)
  )
)

;; Update device location
(define-public (update-device-location (device-id uint) (new-lat int) (new-lon int))
  (let
    (
      (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
    )
    (asserts! (is-eq (get owner device-data) tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-location new-lat new-lon) ERR-INVALID-LOCATION)

    (map-set devices
      { device-id: device-id }
      (merge device-data {
        location-lat: new-lat,
        location-lon: new-lon
      })
    )

    (ok true)
  )
)

;; Retire a device
(define-public (retire-device (device-id uint))
  (let
    (
      (device-data (unwrap! (map-get? devices { device-id: device-id }) ERR-DEVICE-NOT-FOUND))
    )
    (asserts! (is-eq (get owner device-data) tx-sender) ERR-NOT-AUTHORIZED)

    ;; Update device count tracking
    (update-device-count (get status device-data) STATUS-RETIRED)

    (map-set devices
      { device-id: device-id }
      (merge device-data { status: STATUS-RETIRED })
    )

    (ok true)
  )
)

;; Read-only Functions

;; Get device information
(define-read-only (get-device (device-id uint))
  (map-get? devices { device-id: device-id })
)

;; Get device capabilities
(define-read-only (get-device-capabilities (device-id uint))
  (map-get? device-capabilities { device-id: device-id })
)

;; Get device metrics
(define-read-only (get-device-metrics (device-id uint))
  (map-get? device-metrics { device-id: device-id })
)

;; Get devices owned by a principal
(define-read-only (get-devices-by-owner (owner principal))
  (map-get? device-owners { owner: owner })
)

;; Get total device count
(define-read-only (get-total-devices)
  (var-get total-devices)
)

;; Get active device count
(define-read-only (get-active-devices)
  (var-get active-devices)
)

;; Check if device is online (heartbeat within last 100 blocks)
(define-read-only (is-device-online (device-id uint))
  (match (map-get? devices { device-id: device-id })
    device-data
      (let
        (
          (blocks-since-heartbeat (- block-height (get last-heartbeat device-data)))
        )
        (and
          (< blocks-since-heartbeat u100)
          (is-eq (get status device-data) STATUS-ACTIVE)
        )
      )
    false
  )
)

;; Get device uptime percentage
(define-read-only (get-device-uptime-percentage (device-id uint))
  (match (map-get? devices { device-id: device-id })
    device-data
      (let
        (
          (total-blocks (- block-height (get registration-block device-data)))
          (uptime-blocks (get total-uptime device-data))
        )
        (if (> total-blocks u0)
          (/ (* uptime-blocks u100) total-blocks)
          u0
        )
      )
    u0
  )
)

;; Check if device needs maintenance (performance score < 50 or high usage)
(define-read-only (needs-maintenance (device-id uint))
  (match (map-get? devices { device-id: device-id })
    device-data
      (match (map-get? device-metrics { device-id: device-id })
        metrics
          (or
            (< (get performance-score device-data) u50)
            (or
              (> (get cpu-usage metrics) u90)
              (or
                (> (get memory-usage metrics) u90)
                (< (get battery-level metrics) u20)
              )
            )
          )
        false
      )
    false
  )
)
