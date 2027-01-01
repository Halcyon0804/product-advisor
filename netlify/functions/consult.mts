export {default} from '../advisor.mts'
export const config = {
  path: '/api/consult',
  rateLimit: {action: 'rate_limit', aggregateBy: ['ip', 'domain'], windowSize: 60, windowLimit: 10}
}
