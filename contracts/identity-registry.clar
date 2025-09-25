;; Decentralized Identity Registry Contract
;; Store and verify digital identities with user-controlled access permissions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-identity-not-found (err u102))
(define-constant err-identity-exists (err u103))
(define-constant err-invalid-credential (err u104))
(define-constant err-credential-revoked (err u105))
(define-constant err-invalid-issuer (err u106))
(define-constant err-access-denied (err u107))
(define-constant err-invalid-signature (err u108))
(define-constant err-credential-expired (err u109))
(define-constant err-invalid-schema (err u110))

;; Data Variables
(define-data-var identity-counter uint u0)
(define-data-var credential-counter uint u0)
(define-data-var issuer-counter uint u0)
(define-data-var total-identities uint u0)

;; Data Maps
(define-map identities
  { identity-id: uint }
  {
    owner: principal,
    name: (string-ascii 100),
    data-hash: (buff 32),
    public-key: (buff 33),
    created-at: uint,
    updated-at: uint,
    is-verified: bool,
    verification-level: uint,
    status: (string-ascii 20)
  }
)

(define-map identity-credentials
  { identity-id: uint, credential-id: uint }
  {
    credential-type: (string-ascii 50),
    issuer: principal,
    data-hash: (buff 32),
    issue-date: uint,
    expiry-date: (optional uint),
    is-revoked: bool,
    verification-signature: (buff 65),
    schema-id: uint
  }
)

(define-map access-permissions
  { identity-id: uint, requester: principal }
  {
    granted-scopes: (list 10 (string-ascii 50)),
    permission-level: uint,
    granted-at: uint,
    expires-at: (optional uint),
    is-active: bool
  }
)

(define-map credential-issuers
  { issuer: principal }
  {
    name: (string-ascii 100),
    authority-level: uint,
    is-authorized: bool,
    registration-date: uint,
    issued-credentials: uint,
    public-key: (buff 33)
  }
)

(define-map credential-schemas
  { schema-id: uint }
  {
    name: (string-ascii 50),
    description: (string-ascii 200),
    required-fields: (list 10 (string-ascii 30)),
    created-by: principal,
    created-at: uint,
    is-active: bool
  }
)

(define-map identity-verifications
  { identity-id: uint, verifier: principal }
  {
    verification-type: (string-ascii 50),
    verification-data: (buff 32),
    verified-at: uint,
    confidence-score: uint,
    is-valid: bool
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-identity-owner (identity-id uint))
  (match (map-get? identities { identity-id: identity-id })
    identity
    (is-eq tx-sender (get owner identity))
    false
  )
)

(define-private (is-authorized-issuer (issuer principal))
  (default-to false (get is-authorized (map-get? credential-issuers { issuer: issuer })))
)

(define-private (generate-identity-hash (name (string-ascii 100)) (owner principal))
  (sha256 (concat
    (concat
      (unwrap-panic (to-consensus-buff? name))
      (unwrap-panic (to-consensus-buff? owner))
    )
    (unwrap-panic (to-consensus-buff? stacks-block-height))
  ))
)

(define-private (validate-credential-signature (credential-data (buff 32)) (signature (buff 65)) (issuer-key (buff 33)))
  ;; Simplified signature validation - in production would use cryptographic verification
  (> (len signature) u60)
)

;; Public Functions

;; Register a new credential issuer
(define-public (register-issuer 
  (issuer principal) 
  (name (string-ascii 100)) 
  (authority-level uint)
  (public-key (buff 33))
)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= authority-level u100) err-invalid-credential)
    (var-set issuer-counter (+ (var-get issuer-counter) u1))
    (map-set credential-issuers
      { issuer: issuer }
      {
        name: name,
        authority-level: authority-level,
        is-authorized: true,
        registration-date: stacks-block-height,
        issued-credentials: u0,
        public-key: public-key
      }
    )
    (ok true)
  )
)

;; Create a new credential schema
(define-public (create-credential-schema
  (name (string-ascii 50))
  (description (string-ascii 200))
  (required-fields (list 10 (string-ascii 30)))
)
  (let
    (
      (schema-id (+ (var-get credential-counter) u1))
    )
    (asserts! (is-authorized-issuer tx-sender) err-unauthorized)
    (var-set credential-counter schema-id)
    (map-set credential-schemas
      { schema-id: schema-id }
      {
        name: name,
        description: description,
        required-fields: required-fields,
        created-by: tx-sender,
        created-at: stacks-block-height,
        is-active: true
      }
    )
    (ok schema-id)
  )
)

;; Create a new digital identity
(define-public (create-identity 
  (name (string-ascii 100)) 
  (public-key (buff 33))
)
  (let
    (
      (identity-id (+ (var-get identity-counter) u1))
      (data-hash (generate-identity-hash name tx-sender))
    )
    (var-set identity-counter identity-id)
    (var-set total-identities (+ (var-get total-identities) u1))
    (map-set identities
      { identity-id: identity-id }
      {
        owner: tx-sender,
        name: name,
        data-hash: data-hash,
        public-key: public-key,
        created-at: stacks-block-height,
        updated-at: stacks-block-height,
        is-verified: false,
        verification-level: u0,
        status: "active"
      }
    )
    (ok identity-id)
  )
)

;; Issue a verifiable credential
(define-public (issue-credential
  (identity-id uint)
  (credential-type (string-ascii 50))
  (data-hash (buff 32))
  (expiry-date (optional uint))
  (signature (buff 65))
  (schema-id uint)
)
  (let
    (
      (identity (unwrap! (map-get? identities { identity-id: identity-id }) err-identity-not-found))
      (issuer-info (unwrap! (map-get? credential-issuers { issuer: tx-sender }) err-invalid-issuer))
      (credential-id (+ (var-get credential-counter) u1))
    )
    (asserts! (is-authorized-issuer tx-sender) err-unauthorized)
    (asserts! (validate-credential-signature data-hash signature (get public-key issuer-info)) err-invalid-signature)
    (var-set credential-counter credential-id)
    
    ;; Create credential
    (map-set identity-credentials
      { identity-id: identity-id, credential-id: credential-id }
      {
        credential-type: credential-type,
        issuer: tx-sender,
        data-hash: data-hash,
        issue-date: stacks-block-height,
        expiry-date: expiry-date,
        is-revoked: false,
        verification-signature: signature,
        schema-id: schema-id
      }
    )
    
    ;; Update issuer statistics
    (map-set credential-issuers
      { issuer: tx-sender }
      (merge issuer-info {
        issued-credentials: (+ (get issued-credentials issuer-info) u1)
      })
    )
    
    (ok credential-id)
  )
)

;; Grant access permission to a service provider
(define-public (grant-access
  (identity-id uint)
  (requester principal)
  (scopes (list 10 (string-ascii 50)))
  (permission-level uint)
  (duration (optional uint))
)
  (let
    (
      (expires-at (match duration
        some-duration (some (+ stacks-block-height some-duration))
        none
      ))
    )
    (asserts! (is-identity-owner identity-id) err-unauthorized)
    (asserts! (<= permission-level u100) err-invalid-credential)
    (map-set access-permissions
      { identity-id: identity-id, requester: requester }
      {
        granted-scopes: scopes,
        permission-level: permission-level,
        granted-at: stacks-block-height,
        expires-at: expires-at,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Revoke access permission
(define-public (revoke-access (identity-id uint) (requester principal))
  (let
    (
      (permission (unwrap! (map-get? access-permissions { identity-id: identity-id, requester: requester }) err-access-denied))
    )
    (asserts! (is-identity-owner identity-id) err-unauthorized)
    (map-set access-permissions
      { identity-id: identity-id, requester: requester }
      (merge permission { is-active: false })
    )
    (ok true)
  )
)

;; Revoke a credential
(define-public (revoke-credential (identity-id uint) (credential-id uint))
  (let
    (
      (credential (unwrap! (map-get? identity-credentials { identity-id: identity-id, credential-id: credential-id }) err-invalid-credential))
    )
    (asserts! (or (is-eq tx-sender (get issuer credential)) (is-identity-owner identity-id)) err-unauthorized)
    (map-set identity-credentials
      { identity-id: identity-id, credential-id: credential-id }
      (merge credential { is-revoked: true })
    )
    (ok true)
  )
)

;; Verify an identity
(define-public (verify-identity 
  (identity-id uint) 
  (verification-type (string-ascii 50))
  (verification-data (buff 32))
  (confidence-score uint)
)
  (let
    (
      (identity (unwrap! (map-get? identities { identity-id: identity-id }) err-identity-not-found))
    )
    (asserts! (is-authorized-issuer tx-sender) err-unauthorized)
    (asserts! (<= confidence-score u100) err-invalid-credential)
    
    ;; Record verification
    (map-set identity-verifications
      { identity-id: identity-id, verifier: tx-sender }
      {
        verification-type: verification-type,
        verification-data: verification-data,
        verified-at: stacks-block-height,
        confidence-score: confidence-score,
        is-valid: true
      }
    )
    
    ;; Update identity verification status
    (map-set identities
      { identity-id: identity-id }
      (merge identity {
        is-verified: (>= confidence-score u70),
        verification-level: confidence-score,
        updated-at: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Update identity information
(define-public (update-identity (identity-id uint) (new-name (string-ascii 100)))
  (let
    (
      (identity (unwrap! (map-get? identities { identity-id: identity-id }) err-identity-not-found))
      (new-hash (generate-identity-hash new-name tx-sender))
    )
    (asserts! (is-identity-owner identity-id) err-unauthorized)
    (map-set identities
      { identity-id: identity-id }
      (merge identity {
        name: new-name,
        data-hash: new-hash,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get identity information
(define-read-only (get-identity-info (identity-id uint))
  (map-get? identities { identity-id: identity-id })
)

;; Get credential information
(define-read-only (get-credential-info (identity-id uint) (credential-id uint))
  (map-get? identity-credentials { identity-id: identity-id, credential-id: credential-id })
)

;; Get access permissions
(define-read-only (get-access-permissions (identity-id uint) (requester principal))
  (map-get? access-permissions { identity-id: identity-id, requester: requester })
)

;; Get issuer information
(define-read-only (get-issuer-info (issuer principal))
  (map-get? credential-issuers { issuer: issuer })
)

;; Get credential schema
(define-read-only (get-credential-schema (schema-id uint))
  (map-get? credential-schemas { schema-id: schema-id })
)

;; Get verification information
(define-read-only (get-verification-info (identity-id uint) (verifier principal))
  (map-get? identity-verifications { identity-id: identity-id, verifier: verifier })
)

;; Verify credential validity
(define-read-only (verify-credential (identity-id uint) (credential-id uint))
  (match (map-get? identity-credentials { identity-id: identity-id, credential-id: credential-id })
    credential
    (ok {
      is-valid: (and
        (not (get is-revoked credential))
        (match (get expiry-date credential)
          some-expiry (< stacks-block-height some-expiry)
          true
        )
      ),
      issuer: (get issuer credential),
      issue-date: (get issue-date credential),
      credential-type: (get credential-type credential)
    })
    err-invalid-credential
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-identities: (var-get total-identities),
    identity-counter: (var-get identity-counter),
    credential-counter: (var-get credential-counter),
    issuer-counter: (var-get issuer-counter)
  }
)

;; Check if identity has valid access to resource
(define-read-only (has-access (identity-id uint) (requester principal) (required-scope (string-ascii 50)))
  (match (map-get? access-permissions { identity-id: identity-id, requester: requester })
    permission
    (and
      (get is-active permission)
      (match (get expires-at permission)
        some-expiry (> some-expiry stacks-block-height)
        true
      )
      (is-some (index-of (get granted-scopes permission) required-scope))
    )
    false
  )
)

;; Check if identity is verified
(define-read-only (is-identity-verified (identity-id uint))
  (default-to false (get is-verified (map-get? identities { identity-id: identity-id })))
)

;; Get identity verification level
(define-read-only (get-verification-level (identity-id uint))
  (default-to u0 (get verification-level (map-get? identities { identity-id: identity-id })))
)

;; title: identity-registry
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

