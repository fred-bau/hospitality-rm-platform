with

h1 as (
    select 'resort' as hotel, * from {{ source('raw', 'h1_bookings') }}
),

h2 as (
    select 'city' as hotel, * from {{ source('raw', 'h2_bookings') }}
),

unioned as (
    select * from h1
    union all
    select * from h2
),

cleaned as (
    select
        hotel,

        -- status
        safe_cast(trim(IsCanceled) as int64) = 1                         as is_canceled,
        trim(ReservationStatus)                                          as reservation_status,
        safe.parse_date('%Y-%m-%d', trim(ReservationStatusDate))         as reservation_status_date,

        -- arrival and stay
        safe.parse_date(
            '%Y-%B-%d',
            concat(trim(ArrivalDateYear), '-', trim(ArrivalDateMonth), '-', trim(ArrivalDateDayOfMonth))
        )                                                                as arrival_date,
        safe_cast(trim(ArrivalDateWeekNumber) as int64)                  as arrival_week_number,
        safe_cast(trim(LeadTime) as int64)                               as lead_time_days,
        safe_cast(trim(StaysInWeekendNights) as int64)                   as stays_weekend_nights,
        safe_cast(trim(StaysInWeekNights) as int64)                      as stays_week_nights,

        -- guests
        safe_cast(trim(Adults) as int64)                                 as adults,
        safe_cast(trim(Children) as int64)                               as children,
        safe_cast(trim(Babies) as int64)                                 as babies,
        nullif(trim(Country), 'NULL')                                    as country,
        safe_cast(trim(IsRepeatedGuest) as int64) = 1                    as is_repeated_guest,
        safe_cast(trim(PreviousCancellations) as int64)                  as previous_cancellations,
        safe_cast(trim(PreviousBookingsNotCanceled) as int64)            as previous_bookings_not_canceled,

        -- commercial
        trim(MarketSegment)                                              as market_segment,
        trim(DistributionChannel)                                        as distribution_channel,
        trim(CustomerType)                                               as customer_type,
        trim(DepositType)                                                as deposit_type,
        nullif(trim(Agent), 'NULL')                                      as agent_id,
        nullif(trim(Company), 'NULL')                                    as company_id,
        safe_cast(trim(ADR) as numeric)                                  as avg_nightly_rate,

        -- room and services
        trim(Meal)                                                       as meal,
        trim(ReservedRoomType)                                           as reserved_room_type,
        trim(AssignedRoomType)                                           as assigned_room_type,
        safe_cast(trim(BookingChanges) as int64)                         as booking_changes,
        safe_cast(trim(DaysInWaitingList) as int64)                      as days_in_waiting_list,
        safe_cast(trim(RequiredCarParkingSpaces) as int64)               as required_car_parking_spaces,
        safe_cast(trim(TotalOfSpecialRequests) as int64)                 as total_special_requests

    from unioned
),

final as (
    select
        concat(
            hotel, '-',
            cast(row_number() over (partition by hotel order by to_json_string(cleaned)) as string)
        )                                                                as booking_id,
        *,
    avg_nightly_rate < 0 or avg_nightly_rate > {{ var('max_plausible_nightly_rate') }} as is_rate_outlier
    from cleaned
)

select * from final