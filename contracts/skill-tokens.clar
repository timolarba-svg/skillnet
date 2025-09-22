;; title: skill-tokens
;; version: 1.0.0
;; summary: SkillNet skill tokenization contract for managing fungible skill tokens
;; description: This contract manages the issuance, transfer, and metadata of skill tokens
;; representing various competencies and achievements in the SkillNet ecosystem

;; traits
;;

;; token definitions
(define-fungible-token skill-token u1000000000) ;; 1 billion max supply

;; constants
(define-constant ERR_NOT_AUTHORIZED (err u1000))
(define-constant ERR_INSUFFICIENT_BALANCE (err u1001))
(define-constant ERR_TOKEN_NOT_FOUND (err u1002))
(define-constant ERR_ALREADY_EXISTS (err u1003))
(define-constant ERR_INVALID_AMOUNT (err u1004))
(define-constant ERR_TRANSFER_FAILED (err u1005))
(define-constant ERR_MINT_FAILED (err u1006))
(define-constant CONTRACT_OWNER tx-sender)

;; data vars
(define-data-var contract-owner principal tx-sender)
(define-data-var token-name (string-ascii 32) "SkillNet Token")
(define-data-var token-symbol (string-ascii 10) "SKILL")
(define-data-var token-uri (optional (string-utf8 256)) (some u"https://skillnet.com/metadata"))
(define-data-var token-decimals uint u6)
(define-data-var next-skill-id uint u1)

;; data maps
(define-map authorized-minters principal bool)
(define-map skill-metadata uint {
  name: (string-utf8 100),
  category: (string-ascii 50),
  difficulty: uint,
  value: uint,
  issuer: principal,
  created-at: uint
})
(define-map user-skills principal (list 50 uint))
(define-map skill-holders uint (list 100 principal))

;; public functions

;; SIP-010 Standard Functions
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    (asserts! (or (is-eq tx-sender sender) (is-eq contract-caller sender)) ERR_NOT_AUTHORIZED)
    (ft-transfer? skill-token amount sender recipient)
  )
)

(define-public (mint (amount uint) (recipient principal))
  (begin
    (asserts! (or (is-eq tx-sender (var-get contract-owner)) 
                  (default-to false (map-get? authorized-minters tx-sender))) ERR_NOT_AUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    (ft-mint? skill-token amount recipient)
  )
)

(define-public (burn (amount uint))
  (begin
    (asserts! (>= (ft-get-balance skill-token tx-sender) amount) ERR_INSUFFICIENT_BALANCE)
    (ft-burn? skill-token amount tx-sender)
  )
)

;; Skill Management Functions
(define-public (create-skill-token (name (string-utf8 100)) (category (string-ascii 50)) (difficulty uint) (value uint) (initial-supply uint))
  (let (
    (skill-id (var-get next-skill-id))
  )
    (asserts! (or (is-eq tx-sender (var-get contract-owner)) 
                  (default-to false (map-get? authorized-minters tx-sender))) ERR_NOT_AUTHORIZED)
    (asserts! (> initial-supply u0) ERR_INVALID_AMOUNT)
    (asserts! (<= difficulty u10) ERR_INVALID_AMOUNT) ;; difficulty scale 1-10
    
    (map-set skill-metadata skill-id {
      name: name,
      category: category,
      difficulty: difficulty,
      value: value,
      issuer: tx-sender,
      created-at: stacks-block-height
    })
    
    (var-set next-skill-id (+ skill-id u1))
    (try! (ft-mint? skill-token initial-supply tx-sender))
    (ok skill-id)
  )
)

(define-public (award-skill (skill-id uint) (recipient principal) (amount uint))
  (let (
    (skill-data (unwrap! (map-get? skill-metadata skill-id) ERR_TOKEN_NOT_FOUND))
    (current-skills (default-to (list) (map-get? user-skills recipient)))
  )
    (asserts! (is-eq tx-sender (get issuer skill-data)) ERR_NOT_AUTHORIZED)
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    
    ;; Transfer tokens to recipient
    (try! (ft-transfer? skill-token amount tx-sender recipient))
    
    ;; Update user skills list if not already present
    (if (is-none (index-of current-skills skill-id))
      (map-set user-skills recipient (unwrap! (as-max-len? (append current-skills skill-id) u50) ERR_TRANSFER_FAILED))
      true
    )
    
    ;; Update skill holders
    (let (
      (current-holders (default-to (list) (map-get? skill-holders skill-id)))
    )
      (if (is-none (index-of current-holders recipient))
        (map-set skill-holders skill-id (unwrap! (as-max-len? (append current-holders recipient) u100) ERR_TRANSFER_FAILED))
        true
      )
    )
    
    (ok amount)
  )
)

(define-public (set-authorized-minter (minter principal) (authorized bool))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    (ok (map-set authorized-minters minter authorized))
  )
)

(define-public (set-token-uri (new-uri (optional (string-utf8 256))))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    (var-set token-uri new-uri)
    (ok true)
  )
)

(define-public (transfer-ownership (new-owner principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-owner)) ERR_NOT_AUTHORIZED)
    (var-set contract-owner new-owner)
    (ok true)
  )
)

;; read only functions

;; SIP-010 Standard Read Functions
(define-read-only (get-name)
  (ok (var-get token-name))
)

(define-read-only (get-symbol)
  (ok (var-get token-symbol))
)

(define-read-only (get-decimals)
  (ok (var-get token-decimals))
)

(define-read-only (get-balance (who principal))
  (ok (ft-get-balance skill-token who))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply skill-token))
)

(define-read-only (get-token-uri)
  (ok (var-get token-uri))
)

;; Skill Query Functions
(define-read-only (get-skill-metadata (skill-id uint))
  (map-get? skill-metadata skill-id)
)

(define-read-only (get-user-skills (user principal))
  (default-to (list) (map-get? user-skills user))
)

(define-read-only (get-skill-holders (skill-id uint))
  (default-to (list) (map-get? skill-holders skill-id))
)

(define-read-only (get-next-skill-id)
  (var-get next-skill-id)
)

(define-read-only (is-authorized-minter (minter principal))
  (default-to false (map-get? authorized-minters minter))
)

(define-read-only (get-contract-owner)
  (var-get contract-owner)
)

;; private functions

(define-private (is-valid-skill-id (skill-id uint))
  (< skill-id (var-get next-skill-id))
)

;; Initialize contract
(begin
  (map-set authorized-minters (var-get contract-owner) true)
)
