{% macro grade_action(action, outcome) %}
    case
        when {{ action }} = 'raise' and {{ outcome }} in ('compression', 'strong') then 'right'
        when {{ action }} = 'raise' and {{ outcome }} = 'soft'                     then 'wrong'
        when {{ action }} = 'lower' and {{ outcome }} = 'soft'                     then 'right'
        when {{ action }} = 'lower' and {{ outcome }} in ('compression', 'strong') then 'wrong'
        when {{ action }} = 'hold'  and {{ outcome }} = 'normal'                   then 'right'
        when {{ action }} = 'hold'  and {{ outcome }} = 'compression'              then 'missed raise'
        when {{ action }} = 'hold'  and {{ outcome }} = 'soft'                     then 'missed cut'
        else 'neutral'
    end
{% endmacro %}